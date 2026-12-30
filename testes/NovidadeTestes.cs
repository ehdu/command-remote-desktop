using CommandRemoteDesktop;

[Collection("pasta")]
public sealed class NovidadeTestes : IDisposable
{
    readonly string antes = Registro.Pasta, raiz = Path.Combine(Path.GetTempPath(), "crd-teste-" + Guid.NewGuid().ToString("N"));
    static readonly DateTime Hoje = new(2027, 1, 10, 12, 0, 0, DateTimeKind.Utc);
    int perguntas;
    public NovidadeTestes() { Registro.Pasta = Path.Combine(raiz, "app"); }
    public void Dispose() { Registro.Pasta = antes; if (Directory.Exists(raiz)) Directory.Delete(raiz, true); }
    Task<string?> Procurar(DateTime quando, string? tag, string atual = "0.0.21") =>
        Novidade.Procurar(atual, quando, () => { perguntas++; return Task.FromResult(tag == null ? null : $"{{\"tag_name\":\"{tag}\"}}"); });

    [Theory]
    [InlineData("{\"tag_name\":\"v0.0.22\"}", "0.0.22")]
    [InlineData("{\"tag_name\":\"v1.2.3-beta\"}", null)]
    [InlineData("{\"tag_name\":\"clique aqui\"}", null)]
    [InlineData("{\"tag_name\":7}", null)]
    [InlineData("{\"message\":\"Not Found\"}", null)]
    [InlineData("[]", null)]
    [InlineData("<html>", null)]
    [InlineData(null, null)]
    public void SoAceitaUmNumeroDeVersao(string? json, string? quer) => Assert.Equal(quer, Novidade.Numero(json));

    [Fact]
    public async Task PerguntaUmaVezPorDiaELembraDaResposta()
    {
        Assert.Equal("0.0.22", await Procurar(Hoje, "v0.0.22"));
        Assert.Equal("0.0.22", await Procurar(Hoje.AddHours(23), "v0.0.23")); Assert.Equal(1, perguntas);
        Assert.Equal("0.0.23", await Procurar(Hoje.AddHours(25), "v0.0.23")); Assert.Equal(2, perguntas);
        Assert.Null(await Procurar(Hoje.AddHours(26), null, "0.0.23")); // ja atualizou
    }
    [Fact] public async Task MesmaOuMaisVelhaNaoAvisa() { Assert.Null(await Procurar(Hoje, "v0.0.21")); Assert.Null(await Procurar(Hoje.AddDays(2), "v0.0.9")); }
    [Fact] public async Task SemRespostaFicaQuietoAteOOutroDia() { Assert.Null(await Procurar(Hoje, null)); Assert.Null(await Procurar(Hoje.AddHours(1), "v0.0.22")); Assert.Equal(1, perguntas); }
    [Fact] public async Task RelogioQueVoltouPerguntaDeNovo() { await Procurar(Hoje.AddYears(5), null); Assert.Equal("0.0.22", await Procurar(Hoje, "v0.0.22")); }

    [Fact]
    public async Task DesligadoNaoPerguntaNada()
    {
        var c = Config.Ler(); Assert.True(c.AvisarVersao); c.AvisarVersao = false; c.Gravar();
        Assert.Null(await Procurar(Hoje, "v0.0.22")); Assert.Equal(0, perguntas);
    }
    [Fact]
    public async Task NaoApagaUmMacGuardadoEnquantoEsperava()
    {
        await Novidade.Procurar("0.0.21", Hoje, () => { var c = Config.Ler(); c.Maquinas.Add(new Maquina { Endereco = "mac1" }); c.Gravar(); return Task.FromResult<string?>("{\"tag_name\":\"v0.0.22\"}"); });
        Assert.Equal("mac1", Assert.Single(Config.Ler().Maquinas).Endereco);
    }
}
