using System.Text.Json;
using CommandRemoteDesktop;

/// The stored Macs must not vanish because of a damaged or busy file.
[Collection("folder")]
public sealed class ConfigTests : IDisposable
{
    readonly string before = Log.Folder, root = Path.Combine(Path.GetTempPath(), "crd-test-" + Guid.NewGuid().ToString("N"));
    string ConfigPath => Path.Combine(Log.Folder, "config.json");
    string SoundReserve => ConfigPath + ".reserva";
    string DamagedPath => ConfigPath + ".danificado";

    public ConfigTests() { Log.Folder = Path.Combine(root, "app"); }
    public void Dispose() { Log.Folder = before; if (Directory.Exists(root)) Directory.Delete(root, true); }

    static void Persist(params string[] addresses)
    {
        var c = new Config();
        foreach (var e in addresses) c.Macs.Add(new SavedMac { Address = e, Identity = "AA" + e });
        c.Save();
    }
    static string[] ReadBytes() => [.. Config.Read().Macs.Select(m => m.Address)];

    [Fact]
    public void ExistingUsersKeepOneMinute()
    {
        Directory.CreateDirectory(Log.Folder);
        File.WriteAllText(ConfigPath, """{"Maquinas": [{"Endereco": "mac1", "Bloquear": true}]}""");
        Assert.Equal(60, Config.Read().Macs[0].Grace);
    }

    [Fact]
    public void UnwritableLogDoesNotCrashTheApp()
    {
        Log.Write("one"); var path = Path.Combine(Log.Folder, "registro.txt");
        File.SetAttributes(path, FileAttributes.ReadOnly);
        try { Log.Write("two"); } finally { File.SetAttributes(path, FileAttributes.Normal); }
        Assert.Single(File.ReadAllLines(path));
    }

    [Fact] public void FirstRunStartsEmpty() => Assert.Empty(ReadBytes());

    [Fact]
    public void SavesAndLoads()
    {
        Persist("mac1", "mac2");
        Assert.Equal(["mac1", "mac2"], ReadBytes());
        Assert.Equal("AAmac1", Config.Read().Macs[0].Identity);
        Assert.Equal(["config.json", "config.json.reserva"], Directory.GetFiles(Log.Folder).Select(Path.GetFileName).Where(n => n != "registro.txt").Order());
    }

    [Theory]
    [InlineData("")]
    [InlineData("null")]
    [InlineData("{\"Maquinas\": [{\"Ender")]
    [InlineData("{\"Maquinas\": null}")]
    public void DamagedFileComesBackFromTheBackup(string content)
    {
        Persist("mac1");
        File.WriteAllText(ConfigPath, content);
        Assert.Equal(["mac1"], ReadBytes());
        Assert.Equal(content, File.ReadAllText(DamagedPath));
    }

    [Fact]
    public void MissingFileComesBackFromTheBackup()
    {
        Persist("mac1");
        File.Delete(ConfigPath);
        Assert.Equal(["mac1"], ReadBytes());
    }

    [Fact]
    public void BusyFileIsNotErasedByTheNextSave()
    {
        Persist("mac1");
        Config readOne;
        using (File.Open(ConfigPath, FileMode.Open, FileAccess.Read, FileShare.None)) readOne = Config.Read();
        Assert.Empty(readOne.Macs);
        readOne.Macs.Add(new SavedMac { Address = "another" });
        readOne.Save();
        Assert.Equal(["mac1"], ReadBytes());
    }

    [Fact]
    public void FileBusyForAMomentIsRead()
    {
        Persist("mac1");
        var f = File.Open(ConfigPath, FileMode.Open, FileAccess.Read, FileShare.None);
        var releases = new Thread(() => { Thread.Sleep(60); f.Dispose(); }); // its own thread: the task queue lags on a busy machine
        releases.Start();
        Assert.Equal(["mac1"], ReadBytes());
        releases.Join();
    }

    [Fact]
    public void RemovedMacStaysInNoFile()
    {
        Persist("mac1", "secret-mac");
        File.WriteAllText(DamagedPath, "secret-mac");
        var c = Config.Read();
        c.Macs.RemoveAll(m => m.Address == "secret-mac");
        c.Save(); Config.ForgetDamaged();
        Assert.All(Directory.GetFiles(Log.Folder, "config*"), a => Assert.DoesNotContain("secret-mac", File.ReadAllText(a)));
    }

    [Fact]
    public void ReadsTheOldSingleMacFormat()
    {
        Directory.CreateDirectory(Log.Folder);
        File.WriteAllText(ConfigPath, "{\"Endereco\":\"old-mac\",\"Usuario\":\"me\"}");
        Assert.Equal(["old-mac"], ReadBytes());
    }

    [Fact]
    public void ImportsFromTheOldAppName()
    {
        var p = Path.Combine(root, "MacRemoto"); Directory.CreateDirectory(p);
        File.WriteAllText(Path.Combine(p, "config.json"), "{\"Maquinas\":[{\"Endereco\":\"older-mac\"}]}");
        Assert.Equal(["older-mac"], ReadBytes());
    }
}

/// Names written to disk or sent over the network. Older versions depend on them: if one of these tests fails, undo the rename.
public class StoredNamesTests
{
    static string[] Names(object o) => [.. JsonSerializer.SerializeToElement(o).EnumerateObject().Select(p => p.Name)];

    [Fact]
    public void SavedSettings()
    {
        Assert.Equal(["Maquinas", "Tema", "AvisarVersao", "VersaoConsultada", "VersaoVista"], Names(new Config()));
        Assert.Equal(["Endereco", "Nome", "Identidade", "Usuario", "Senha", "TelaCheia", "Janela", "Escala", "MaxMbps", "Som", "Copiar", "Teclas", "Bloquear", "Tolerancia", "ApagarMonitor", "ForaDosRecentes"], Names(new SavedMac()));
    }

    [Fact]
    public void FileListOnTheNetwork()
    {
        var list = new FileList(7, [new("a", 1, false)], true, true);
        Assert.Equal("""{"id":7,"itens":[{"nome":"a","tam":1,"pasta":false}],"imagem":true,"segue":true,"Total":1}""", JsonSerializer.Serialize(list));
        Assert.Equal(list.items[0], JsonSerializer.Deserialize<FileList>("""{"id":7,"itens":[{"nome":"a","tam":1,"pasta":false}]}""")!.items[0]);
    }
}
