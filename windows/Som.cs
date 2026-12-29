using System.Buffers.Binary;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace CommandRemoteDesktop;

/// Toca o som do Mac. Pacote: [taxa: 4 bytes][canais: 1 byte][PCM 16 bits].
sealed class Som : IDisposable
{
    WasapiOut? saida;
    BufferedWaveProvider? fila;
    int taxa, canais;
    long tentarDepois;
    readonly Reserva reserva = new();

    public void Tocar(byte[] d)
    {
        if (d.Length < 7 || Environment.TickCount64 < tentarDepois) return;
        try
        {
            int t = BinaryPrimitives.ReadInt32BigEndian(d), c = d[4];
            if (saida == null || t != taxa || c != canais || saida.PlaybackState == PlaybackState.Stopped) Abrir(t, c);
            int porMs = taxa * canais * 2 / 1000;
            var (silencio, cortar) = reserva.Chegou(fila!.BufferedBytes / porMs, Environment.TickCount64);
            Anotar(silencio, cortar);
            if (cortar > 0) fila.Read(new byte[cortar * porMs], 0, cortar * porMs);
            if (silencio > 0) fila.AddSamples(new byte[silencio * porMs], 0, silencio * porMs);
            fila.AddSamples(d, 5, d.Length - 5);
        }
        catch (Exception e) { Registro.Escrever("som: " + e.Message); Fechar(); tentarDepois = Environment.TickCount64 + 5000; }
    }

    // Resumo a cada 5 s, para saber se o som falhou por falta ou por excesso.
    long resDesde, resUltimo;
    int resPacotes, resFaltas, resVao, resCortado;
    void Anotar(int silencio, int cortar)
    {
        long agora = Environment.TickCount64, vao = agora - resUltimo;
        resUltimo = agora;
        if (vao < 600) { resVao = Math.Max(resVao, (int)vao); if (silencio > 0) resFaltas++; }
        resPacotes++; resCortado += cortar;
        if (agora - resDesde < 5000) return;
        if (resPacotes > 30) Registro.Escrever($"som 5s: pacotes={resPacotes} faltas={resFaltas} maiorEspera={resVao}ms cortado={resCortado}ms reserva={reserva.Alvo}ms");
        resDesde = agora; resPacotes = resFaltas = resVao = resCortado = 0;
    }

    void Abrir(int t, int c)
    {
        if (t is < 8000 or > 192000 || c is < 1 or > 2) throw new InvalidDataException("formato de som inesperado");
        Fechar();
        taxa = t; canais = c;
        fila = new BufferedWaveProvider(new WaveFormat(t, 16, c)) { BufferDuration = TimeSpan.FromSeconds(1), DiscardOnBufferOverflow = true };
        saida = new WasapiOut(AudioClientShareMode.Shared, true, 40);
        saida.Init(fila);
        saida.Play();
        Registro.Escrever($"som: {t} Hz, {c} canais");
    }

    void Fechar() { try { saida?.Dispose(); } catch (Exception) { } saida = null; }
    public void Dispose() => Fechar();
}

/// Quanto som guardar antes de tocar. Pouco demais picota quando a rede atrasa; demais deixa o som atras da imagem.
sealed class Reserva
{
    const int Minima = 60, Maxima = 200;
    int alvo = 80, menor = int.MaxValue;
    long ultimo = -10_000, janela, calmaDesde;
    public int Alvo => alvo;

    /// `guardado` = ms que ainda ha para tocar quando chega um pacote. Devolve quantos ms de silencio por antes dele e quantos cortar do que esta guardado.
    public (int Silencio, int Cortar) Chegou(int guardado, long agora)
    {
        bool tocava = agora - ultimo < 600; // o Mac nao manda silencio: uma pausa maior e so falta de som
        if (calmaDesde == 0) calmaDesde = agora;
        ultimo = agora;
        if (guardado == 0)
        {
            if (tocava) { alvo = Math.Min(alvo * 8 / 5, Maxima); calmaDesde = agora; } // faltou som
            Recomecar(agora);
            return (alvo, 0);
        }
        if (!tocava) Recomecar(agora);
        if (agora - calmaDesde > 60_000) { alvo = Math.Max(alvo - 20, Minima); calmaDesde = agora; }
        menor = Math.Min(menor, guardado);
        if (guardado > alvo + 400) { Recomecar(agora); return (0, guardado - alvo); } // travou e veio tudo de uma vez
        if (agora - janela < 8_000) return (0, 0);
        // Em 8 s nunca se chegou perto de usar isto: e so atraso.
        int sobra = menor - alvo;
        Recomecar(agora);
        return (0, sobra > 40 ? sobra : 0);
    }
    void Recomecar(long agora) { menor = int.MaxValue; janela = agora; }
}
