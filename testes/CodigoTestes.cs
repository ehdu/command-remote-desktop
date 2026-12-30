using System.Security.Cryptography;
using System.Text;
using CommandRemoteDesktop;

public class CodigoTestes
{
    /// O mesmo valor esta nos testes do Mac (mac/Testes.swift, "unidades"): os dois lados tem de mostrar o mesmo codigo.
    [Fact] public void IgualAoDoMac() => Assert.Equal("RBW3-FHWH-299Y-NJC3", TelaCodigo.Codigo(Convert.ToHexString(SHA256.HashData("abc"u8))));

    [Theory]
    [InlineData("{\"protocolo\":\"2\",\"versao\":\"0.1.0\"}", 2, "0.1.0")]
    [InlineData("{}", 1, "")]
    [InlineData("nada", 1, "")]
    [InlineData("null", 1, "")]
    public void LeAVersaoDoMac(string json, int numero, string versao) => Assert.Equal((numero, versao), Protocolo.Ler(Encoding.UTF8.GetBytes(json)));

    [Fact]
    public void AVersaoVemDoArquivo()
    {
        var p = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(p, "VERSAO"))) p = Path.GetDirectoryName(p.TrimEnd('\\'))!;
        Assert.Equal(File.ReadAllText(Path.Combine(p, "VERSAO")).Trim(), Protocolo.Versao);
    }

    [Theory]
    [InlineData(1920, 1080, 100, 1920, 1080, false)]
    [InlineData(3840, 2160, 200, 3840, 2160, true)]
    [InlineData(3840, 2160, 150, 5120, 2880, true)]
    public void MedidaDaTela(int l, int a, int escala, int pl, int pa, bool retina)
    {
        var (p, r, _) = Maquina.Medida(new Size(l, a), escala);
        Assert.Equal((new Size(pl, pa), retina), (p, r));
    }

    [Theory]
    [InlineData("a:b?.txt", "a_b_.txt")]
    [InlineData("NUL.txt", "_NUL.txt")]
    [InlineData("fim. ", "fim")]
    [InlineData("..", "_")]
    public void NomeDoMacViraNomeDoWindows(string mac, string windows) => Assert.Equal([windows], Arquivos.Limpo(mac));

    [Fact] public void TextoDoMacGanhaAQuebraDoWindows() => Assert.Equal("a\r\nb\r\n\r\nc", TelaSessao.LinhasDoWindows("a\nb\r\n\nc"));

    [Fact] public void TamanhoAbsurdoNaoDaErro() => Assert.Equal(long.MaxValue, new ListaArq(1, [new("a", long.MaxValue, false), new("b", long.MaxValue, false)]).Total);

    [Fact]
    public void CopiasVelhasSaemMenosAQueAindaPodeSerColada()
    {
        var raiz = Directory.CreateTempSubdirectory("crd-teste-").FullName;
        try
        {
            string Nova(string n) { var d = Path.Combine(raiz, n); Directory.CreateDirectory(d); File.WriteAllText(Path.Combine(d, "x"), ""); return Path.Combine(d, "x"); }
            Nova("colada"); var copiada = Nova("copiada");
            string[] Ficaram(double horas) { Arquivos.Limpar(raiz, [copiada], DateTime.Now.AddHours(horas)); return [.. Directory.GetDirectories(raiz).Select(Path.GetFileName).Order()!]; }
            Assert.Equal(["colada", "copiada"], Ficaram(0.5));
            Assert.Equal(["copiada"], Ficaram(2));
            Assert.Empty(Ficaram(25));
        }
        finally { Directory.Delete(raiz, true); }
    }

    static string[] Nomes(params string[] mac) => Arquivos.Nomes([.. mac.Select(n => new ItemArq(n.TrimEnd('/'), 0, n.EndsWith('/')))]);

    /// Antes, o segundo apagava o primeiro sem avisar.
    [Fact]
    public void NomesQueFicariamIguaisGanhamNumero()
    {
        Assert.Equal(["nota_1.txt", "nota_1 (2).txt", "nota_1 (3).txt", "Foto.png", "foto (2).png"], Nomes("nota:1.txt", "nota?1.txt", "nota*1.txt", "Foto.png", "foto.png"));
        Assert.Equal(["a.txt", "a (2).txt", "a (2) (2).txt"], Nomes("a.txt", "A.txt", "a (2).txt").Select(n => n.ToLowerInvariant()));
        Assert.Equal([".x", ".X (2)", "a", "a (2)"], Nomes(".x", ".X", "a", "a"));
    }

    [Fact]
    public void OQueEstaNaPastaVaiJuntoComEla()
    {
        Assert.Equal(["v1.0", @"v1.0\a", "V1.0 (2)", @"V1.0 (2)\a", @"V1.0 (2)\A (2)", @"v1.0\b"], Nomes("v1.0/", "v1.0/a", "V1.0/", "V1.0/a", "V1.0/A", "v1.0/b"));
        Assert.Equal([@"p\a", "p", @"p\b"], Nomes("p/a", "p/", "p/b")); // a pasta depois do que esta nela
    }
}
