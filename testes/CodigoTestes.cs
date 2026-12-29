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
}
