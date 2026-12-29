using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using Vortice;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;
using Vortice.MediaFoundation;

namespace CommandRemoteDesktop;

/// Descomprime HEVC na placa de video e desenha na janela, tudo numa thread propria.
sealed class Video : IDisposable
{
    readonly IntPtr janela;
    readonly BlockingCollection<byte[]> fila = new();
    readonly Thread thread;
    volatile int largura, altura;      // tela do Mac
    volatile int janelaL, janelaA;     // area da janela
    volatile bool sair;

    public Action? AoConsumir;         // um quadro saiu da fila
    public Action? AoPerder;           // precisa de um quadro completo
    public Action<string>? AoFalhar;
    public int Mostrados;
    public int Descomprimidos;

    ID3D11Device dev = null!;
    ID3D11DeviceContext ctx = null!;
    ID3D11VideoDevice vdev = null!;
    ID3D11VideoContext1 vctx = null!;
    IDXGISwapChain1 troca = null!;
    IMFDXGIDeviceManager gerente = null!;
    IMFTransform? mft;
    ID3D11VideoProcessorEnumerator? enumerador;
    ID3D11VideoProcessor? processador;
    (int, int, int, int) procPara;
    IMFSample? ultimo;
    int trocaL, trocaA, mftL, mftA;
    bool esperarChave = true;
    long ultimoDesenho, maiorVao, desde = Environment.TickCount64;
    int resMostrados, resQuadros, atrasados;
    double gasto;
    long relogio;

    public Video(IntPtr janela, int l, int a)
    {
        this.janela = janela;
        janelaL = l; janelaA = a;
        thread = new Thread(Rodar) { IsBackground = true, Name = "video", Priority = ThreadPriority.AboveNormal };
        thread.Start();
    }

    public void MudarTela(int l, int a) { largura = l; altura = a; }
    public void MudarJanela(int l, int a) { janelaL = l; janelaA = a; }
    public void Quadro(byte[] d) { if (!sair) fila.Add(d); }

    /// Onde a imagem do Mac fica dentro da janela, mantendo a proporcao.
    public static Rectangle Area(int l, int a, int jl, int ja)
    {
        if (l <= 0 || a <= 0) return new Rectangle(0, 0, Math.Max(jl, 1), Math.Max(ja, 1));
        double e = Math.Min((double)jl / l, (double)ja / a);
        if (e is > 1 and < 1.04) e = 1; // quase do tamanho real: melhor nitido, com uma borda fina
        int w = Math.Max(1, (int)Math.Round(l * e)), h = Math.Max(1, (int)Math.Round(a * e));
        return new Rectangle((jl - w) / 2, (ja - h) / 2, w, h);
    }
    public Rectangle AreaAtual => Area(largura, altura, janelaL, janelaA);

    void Rodar()
    {
        try
        {
            Preparar();
            int falhas = 0;
            while (!sair)
            {
                if (!fila.TryTake(out var d, 30))
                {
                    if (ultimo != null && (trocaL != janelaL || trocaA != janelaA)) Desenhar();
                    continue;
                }
                AoConsumir?.Invoke();
                var t0 = System.Diagnostics.Stopwatch.GetTimestamp();
                bool chave = d[0] == 1;
                if (esperarChave && !chave) continue;
                try
                {
                    if (mft == null || mftL != largura || mftA != altura) CriarDecodificador();
                    // Quadros que chegam em dupla aparecem um em cada atualizacao do monitor, em vez de um deles sumir.
                    // Se a fila nao zera sozinha, pula um de vez em quando para o atraso nao se acumular.
                    int fica = fila.Count;
                    atrasados = fica == 0 ? 0 : atrasados + 1;
                    bool pular = fica >= 2 || atrasados > 20;
                    if (Descomprimir(d) && !pular) Desenhar();
                    if (pular) atrasados = 0;
                    esperarChave = false;
                    falhas = 0;
                    gasto += System.Diagnostics.Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
                    resQuadros++;
                    Resumir();
                }
                catch (Exception e) when (++falhas < 5)
                {
                    Registro.Escrever("video: " + e.Message);
                    mft?.Dispose(); mft = null;
                    esperarChave = true;
                    AoPerder?.Invoke();
                }
            }
        }
        catch (Exception e) { Registro.Escrever("video parou: " + e); if (!sair) AoFalhar?.Invoke("Falha no vídeo: " + e.Message); }
        finally { Soltar(); }
    }

    void Resumir()
    {
        long agora = Environment.TickCount64;
        if (agora - desde < 5000) return;
        if (resQuadros > 30) Registro.Escrever($"5s: quadros={resQuadros} mostrados={Mostrados - resMostrados} ms={gasto / resQuadros:0.0} maiorVao={maiorVao}ms area={AreaAtual.Width}x{AreaAtual.Height}");
        desde = agora; resQuadros = 0; resMostrados = Mostrados; gasto = 0; maiorVao = 0;
    }

    void Preparar()
    {
        MediaFactory.MFStartup(true).CheckError();
        D3D11.D3D11CreateDevice((IDXGIAdapter?)null, DriverType.Hardware, DeviceCreationFlags.VideoSupport | DeviceCreationFlags.BgraSupport,
            [FeatureLevel.Level_11_1, FeatureLevel.Level_11_0], out ID3D11Device? d, out ID3D11DeviceContext? c).CheckError();
        dev = d!; ctx = c!;
        using (var mt = dev.QueryInterface<ID3D11Multithread>()) mt.SetMultithreadProtected(true);
        vdev = dev.QueryInterface<ID3D11VideoDevice>();
        vctx = ctx.QueryInterface<ID3D11VideoContext1>();
        gerente = MediaFactory.MFCreateDXGIDeviceManager();
        gerente.ResetDevice(dev).CheckError();

        using var dx = dev.QueryInterface<IDXGIDevice1>();
        dx.MaximumFrameLatency = 1;
        using var placa = dx.GetAdapter();
        using var fabrica = placa.GetParent<IDXGIFactory2>();
        trocaL = Math.Max(janelaL, 8); trocaA = Math.Max(janelaA, 8);
        troca = fabrica.CreateSwapChainForHwnd(dev, janela, new SwapChainDescription1
        {
            Width = (uint)trocaL, Height = (uint)trocaA, Format = Format.B8G8R8A8_UNorm, SampleDescription = new SampleDescription(1, 0),
            BufferUsage = Usage.RenderTargetOutput, BufferCount = 3, Scaling = Scaling.None, SwapEffect = SwapEffect.FlipDiscard, AlphaMode = AlphaMode.Ignore,
        });
        fabrica.MakeWindowAssociation(janela, WindowAssociationFlags.IgnoreAll);
        Registro.Escrever("placa: " + placa.Description.Description);
    }

    void CriarDecodificador()
    {
        mft?.Dispose(); mft = null;
        var entrada = new RegisterTypeInfo { GuidMajorType = MediaTypeGuids.Video, GuidSubtype = VideoFormatGuids.Hevc };
        const uint SINCRONO = 1, ORDENAR = 0x40;
        using var lista = MediaFactory.MFTEnumEx(TransformCategoryGuids.VideoDecoder, SINCRONO | ORDENAR, entrada, null);
        var ativo = lista.FirstOrDefault() ?? throw new Exception(T("O Windows está sem o decodificador HEVC (instale 'Extensões de Vídeo HEVC')."));
        var m = ativo.ActivateObject<IMFTransform>();
        using (var a = m.Attributes)
        {
            a.Set(new Guid("9c27891a-ed7a-40e1-88e8-b22727a024ee"), 1u); // MF_LOW_LATENCY
        }
        m.ProcessMessage(TMessageType.MessageSetD3DManager, (nuint)(nint)gerente.NativePointer);
        mftL = largura; mftA = altura;
        using (var t = MediaFactory.MFCreateMediaType())
        {
            t.Set(MediaTypeAttributeKeys.MajorType, MediaTypeGuids.Video);
            t.Set(MediaTypeAttributeKeys.Subtype, VideoFormatGuids.Hevc);
            t.Set(MediaTypeAttributeKeys.FrameSize, ((ulong)(uint)mftL << 32) | (uint)mftA);
            t.Set(MediaTypeAttributeKeys.InterlaceMode, 2u);
            m.SetInputType(0, t, 0);
        }
        EscolherSaida(m);
        m.ProcessMessage(TMessageType.MessageNotifyBeginStreaming, 0);
        m.ProcessMessage(TMessageType.MessageNotifyStartOfStream, 0);
        mft = m;
        Registro.Escrever($"decodificador pronto {mftL}x{mftA}");
    }

    static void EscolherSaida(IMFTransform m)
    {
        for (int i = 0; ; i++)
        {
            using var t = m.GetOutputAvailableType(0, i); // lanca excecao quando acabam
            if (t.GetGUID(MediaTypeAttributeKeys.Subtype) != VideoFormatGuids.NV12) continue;
            m.SetOutputType(0, t, 0);
            return;
        }
    }

    unsafe bool Descomprimir(byte[] d)
    {
        int n = d.Length - 1;
        using var buf = MediaFactory.MFCreateMemoryBuffer(n);
        buf.Lock(out IntPtr p, out _, out _);
        Marshal.Copy(d, 1, p, n);
        buf.Unlock();
        buf.CurrentLength = n;
        using var amostra = MediaFactory.MFCreateSample();
        amostra.AddBuffer(buf);
        amostra.SampleTime = relogio;
        relogio += 166_667;
        mft!.ProcessInput(0, amostra, 0);

        bool novo = false;
        while (true)
        {
            var o = new OutputDataBuffer();
            var r = mft.ProcessOutput(ProcessOutputFlags.None, 1, ref o, out _);
            o.Events?.Dispose();
            if (r == Vortice.MediaFoundation.ResultCode.TransformNeedMoreInput) return novo;
            if (r == Vortice.MediaFoundation.ResultCode.TransformStreamChange) { o.Sample?.Dispose(); EscolherSaida(mft); continue; }
            r.CheckError();
            if (o.Sample == null) return novo;
            ultimo?.Dispose();
            ultimo = o.Sample;
            Descomprimidos++;
            novo = true;
        }
    }

    void Desenhar()
    {
        if (ultimo == null || janelaL < 8 || janelaA < 8) return;
        if (trocaL != janelaL || trocaA != janelaA)
        {
            trocaL = janelaL; trocaA = janelaA;
            troca.ResizeBuffers(0, (uint)trocaL, (uint)trocaA, Format.Unknown, SwapChainFlags.None).CheckError();
        }
        PrepararProcessador();
        using var mb = ultimo.GetBufferByIndex(0);
        using var db = mb.QueryInterface<IMFDXGIBuffer>();
        using var tex = new ID3D11Texture2D(db.GetResource(typeof(ID3D11Texture2D).GUID));
        using var ent = vdev.CreateVideoProcessorInputView(tex, enumerador!, new VideoProcessorInputViewDescription
        {
            ViewDimension = VideoProcessorInputViewDimension.Texture2D,
            Texture2D = new Texture2DVideoProcessorInputView { MipSlice = 0, ArraySlice = db.SubresourceIndex },
        });
        using var fundo = troca.GetBuffer<ID3D11Texture2D>(0);
        using var sai = vdev.CreateVideoProcessorOutputView(fundo, enumerador!, new VideoProcessorOutputViewDescription
        {
            ViewDimension = VideoProcessorOutputViewDimension.Texture2D,
        });
        vctx.VideoProcessorBlt(processador!, sai, 0, 1, [new VideoProcessorStream { Enable = true, InputSurface = ent }]).CheckError();
        troca.Present(1, PresentFlags.None).CheckError();
        Mostrados++;
        long agora = Environment.TickCount64;
        if (agora - ultimoDesenho < 200) maiorVao = Math.Max(maiorVao, agora - ultimoDesenho);
        ultimoDesenho = agora;
    }

    void PrepararProcessador()
    {
        var alvo = (mftL, mftA, trocaL, trocaA);
        if (processador != null && procPara == alvo) return;
        processador?.Dispose(); enumerador?.Dispose();
        enumerador = vdev.CreateVideoProcessorEnumerator(new VideoProcessorContentDescription
        {
            InputFrameFormat = VideoFrameFormat.Progressive, InputFrameRate = new Rational(60, 1), OutputFrameRate = new Rational(60, 1),
            InputWidth = (uint)mftL, InputHeight = (uint)mftA, OutputWidth = (uint)trocaL, OutputHeight = (uint)trocaA, Usage = VideoUsage.PlaybackNormal,
        });
        processador = vdev.CreateVideoProcessor(enumerador, 0);
        vctx.VideoProcessorSetStreamFrameFormat(processador, 0, VideoFrameFormat.Progressive);
        vctx.VideoProcessorSetStreamColorSpace1(processador, 0, ColorSpaceType.YcbcrStudioG22LeftP709);
        vctx.VideoProcessorSetOutputColorSpace1(processador, ColorSpaceType.RgbFullG22NoneP709);
        vctx.VideoProcessorSetStreamAutoProcessingMode(processador, 0, false);
        vctx.VideoProcessorSetStreamSourceRect(processador, 0, true, new RawRect(0, 0, mftL, mftA)); // corta a sobra (1088 -> 1080)
        var r = Area(mftL, mftA, trocaL, trocaA);
        vctx.VideoProcessorSetStreamDestRect(processador, 0, true, new RawRect(r.Left, r.Top, r.Right, r.Bottom));
        procPara = alvo;
    }

    void Soltar()
    {
        ultimo?.Dispose(); mft?.Dispose(); processador?.Dispose(); enumerador?.Dispose();
        troca?.Dispose(); gerente?.Dispose(); vctx?.Dispose(); vdev?.Dispose(); ctx?.Dispose(); dev?.Dispose();
    }

    public void Dispose() { sair = true; thread.Join(2000); }
}
