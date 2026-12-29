using CommandRemoteDesktop;

/// Precisa de uma placa de video de verdade; o CI deixa este de fora.
[Collection("pasta")]
public class VideoTestes
{
    [Fact, Trait("precisa", "placa")]
    public void RefazAPlacaNaMesmaJanela()
    {
        Exception? erro = null;
        var t = new Thread(() => { try { Rodar(); } catch (Exception e) { erro = e; } });
        t.SetApartmentState(ApartmentState.STA); t.Start();
        Assert.True(t.Join(30_000), "travou");
        if (erro != null) throw new Exception(erro.Message, erro);
    }

    static void Rodar()
    {
        var antes = Registro.Pasta;
        Registro.Pasta = Path.Combine(Path.GetTempPath(), "crd-teste-video");
        try
        {
            using var j = new Form { ClientSize = new Size(320, 200), ShowInTaskbar = false };
            int perdas = 0; string? falha = null;
            var v = new Video(j.Handle, 320, 200) { AoPerder = () => Interlocked.Increment(ref perdas), AoFalhar = m => falha = m };
            for (int vez = 1; vez <= 3; vez++)
            {
                Esperar(() => v.Preparos == vez || falha != null);
                Assert.Null(falha); Assert.Equal(vez, v.Preparos); Assert.Equal(vez - 1, Volatile.Read(ref perdas));
                if (vez == 3) break;
                v.SimularPerda();
                Esperar(() => Volatile.Read(ref perdas) == vez || falha != null);
            }
            v.Dispose();
        }
        finally { Registro.Pasta = antes; }
    }
    static void Esperar(Func<bool> pronto) { for (long ate = Environment.TickCount64 + 8000; !pronto() && Environment.TickCount64 < ate;) { Application.DoEvents(); Thread.Sleep(10); } }
}
