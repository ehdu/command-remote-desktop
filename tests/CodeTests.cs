using System.Security.Cryptography;
using System.Text;
using CommandRemoteDesktop;

public class CodeTests
{
    /// The same value is in the Mac tests (mac/Tests.swift, "units"): both sides must show the same code.
    [Fact] public void SameAsOnTheMac() => Assert.Equal("RBW3-FHWH-299Y-NJC3", CodeWindow.Code(Convert.ToHexString(SHA256.HashData("abc"u8))));

    [Theory]
    [InlineData("{\"protocolo\":\"2\",\"versao\":\"0.1.0\"}", 2, "0.1.0")]
    [InlineData("{}", 1, "")]
    [InlineData("nothing", 1, "")]
    [InlineData("null", 1, "")]
    public void ReadsTheMacVersion(string json, int number, string version) => Assert.Equal((number, version), ProtocolVersion.Read(Encoding.UTF8.GetBytes(json)));

    [Fact]
    public void TheVersionComesFromTheFile()
    {
        var p = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(p, "VERSION"))) p = Path.GetDirectoryName(p.TrimEnd('\\'))!;
        Assert.Equal(File.ReadAllText(Path.Combine(p, "VERSION")).Trim(), ProtocolVersion.Version);
    }

    [Theory]
    [InlineData(1920, 1080, 100, 1920, 1080, false)]
    [InlineData(3840, 2160, 200, 3840, 2160, true)]
    [InlineData(3840, 2160, 150, 5120, 2880, true)]
    public void ScreenMeasure(int l, int a, int scale, int pl, int pa, bool retina)
    {
        var (p, r, _) = SavedMac.ScaledSize(new Size(l, a), scale);
        Assert.Equal((new Size(pl, pa), retina), (p, r));
    }

    [Theory]
    [InlineData("a:b?.txt", "a_b_.txt")]
    [InlineData("NUL.txt", "_NUL.txt")]
    [InlineData("end. ", "end")]
    [InlineData("..", "_")]
    public void MacNameBecomesWindowsName(string mac, string windows) => Assert.Equal([windows], FileTransfer.CleanName(mac));

    [Fact] public void MacTextGetsWindowsLineBreaks() => Assert.Equal("a\r\nb\r\n\r\nc", SessionWindow.WindowsLines("a\nb\r\n\nc"));

    [Fact] public void AbsurdSizeIsNotAnError() => Assert.Equal(long.MaxValue, new FileList(1, [new("a", long.MaxValue, false), new("b", long.MaxValue, false)]).Total);

    [Fact]
    public void OldCopiesLeaveExceptTheOneThatCanStillBePasted()
    {
        var root = Directory.CreateTempSubdirectory("crd-test-").FullName;
        try
        {
            string Fresh(string n) { var d = Path.Combine(root, n); Directory.CreateDirectory(d); File.WriteAllText(Path.Combine(d, "x"), ""); return Path.Combine(d, "x"); }
            Fresh("pasted"); var copied = Fresh("copied");
            string[] Stayed(double hours) { FileTransfer.Cleanup(root, [copied], DateTime.Now.AddHours(hours)); return [.. Directory.GetDirectories(root).Select(Path.GetFileName).Order()!]; }
            Assert.Equal(["copied", "pasted"], Stayed(0.5));
            Assert.Equal(["copied"], Stayed(2));
            Assert.Empty(Stayed(25));
        }
        finally { Directory.Delete(root, true); }
    }

    static string[] Names(params string[] mac) => FileTransfer.Names([.. mac.Select(n => new FileItem(n.TrimEnd('/'), 0, n.EndsWith('/')))]);

    /// Before, the second one erased the first without warning.
    [Fact]
    public void NamesThatWouldMatchGetANumber()
    {
        Assert.Equal(["nota_1.txt", "nota_1 (2).txt", "nota_1 (3).txt", "Foto.png", "foto (2).png"], Names("nota:1.txt", "nota?1.txt", "nota*1.txt", "Foto.png", "foto.png"));
        Assert.Equal(["a.txt", "a (2).txt", "a (2) (2).txt"], Names("a.txt", "A.txt", "a (2).txt").Select(n => n.ToLowerInvariant()));
        Assert.Equal([".x", ".X (2)", "a", "a (2)"], Names(".x", ".X", "a", "a"));
    }

    [Fact]
    public void WhatIsInTheFolderGoesAlongWithIt()
    {
        Assert.Equal(["v1.0", @"v1.0\a", "V1.0 (2)", @"V1.0 (2)\a", @"V1.0 (2)\A (2)", @"v1.0\b"], Names("v1.0/", "v1.0/a", "V1.0/", "V1.0/a", "V1.0/A", "v1.0/b"));
        Assert.Equal([@"p\a", "p", @"p\b"], Names("p/a", "p/", "p/b")); // the folder after what is in it
    }
}
