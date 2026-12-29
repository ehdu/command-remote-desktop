using CommandRemoteDesktop;

public class RedeTestes
{
    static void Repetir(Rede r, int ms, int vezes) { for (int i = 0; i < vezes; i++) r.Medir(ms); }

    [Fact] public void EmCasaSobeAteOMaximo() { var r = new Rede(); Repetir(r, 1, 60); Assert.Equal(80, r.Mbps); Assert.Equal(4, r.Sinal); }
    [Fact] public void ForaDeCasaNaoPassaDoInicial() { var r = new Rede(); Repetir(r, 40, 300); Assert.Equal(Rede.Inicial, r.Mbps); }
    [Fact] public void UmEngasgoIsoladoNaoBaixa() { var r = new Rede(); Repetir(r, 30, 5); r.Medir(300); Repetir(r, 30, 5); Assert.Equal(Rede.Inicial, r.Mbps); }
    [Fact] public void FilaBaixa() { var r = new Rede(); Repetir(r, 30, 10); Repetir(r, 200, 3); Assert.True(r.Mbps < Rede.Inicial); }
    [Fact] public void CopiaDeArquivoNaoBaixa() { var r = new Rede(); Repetir(r, 30, 10); for (int i = 0; i < 20; i++) Assert.False(r.Medir(400, true)); Assert.Equal(Rede.Inicial, r.Mbps); }
    [Fact] public void NuncaPassaDoMinimo() { var r = new Rede(); Repetir(r, 30, 5); Repetir(r, 3000, 50); Assert.Equal(2, r.Mbps); }
    [Fact] public void SemRespostaMostraZero() { var r = new Rede(); r.Medir(3500); Assert.Equal(0, r.Sinal); }
}

public class ReservaTestes
{
    [Fact] public void ComecaComSilencio() => Assert.Equal((80, 0), new Reserva().Chegou(0, 1000));
    [Fact] public void FaltaDeSomAumentaAReserva() { var r = new Reserva(); r.Chegou(0, 1000); r.Chegou(0, 1020); Assert.Equal(128, r.Alvo); for (int i = 0; i < 9; i++) r.Chegou(0, 1040 + i * 20); Assert.Equal(200, r.Alvo); }
    [Fact] public void PausaLongaNaoContaComoFalta() { var r = new Reserva(); r.Chegou(0, 1000); r.Chegou(0, 9000); Assert.Equal(80, r.Alvo); }
    [Fact] public void MuitoAcumuladoECortado() { var r = new Reserva(); r.Chegou(0, 1000); Assert.Equal((0, 520), r.Chegou(600, 1020)); }
}
