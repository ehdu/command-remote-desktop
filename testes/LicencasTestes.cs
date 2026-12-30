using System.Text.Json;
using CommandRemoteDesktop;

/// O .exe leva bibliotecas de outros dentro dele, e a licenca delas pede que o aviso va junto.
public class LicencasTestes
{
    [Fact]
    public void TodaBibliotecaDentroDoExeTemAviso()
    {
        using var r = new StreamReader(typeof(Conexao).Assembly.GetManifestResourceStream("licencas.txt")!);
        var avisos = r.ReadToEnd();
        using var d = JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Testes.deps.json")));
        var libs = d.RootElement.GetProperty("targets").EnumerateObject().SelectMany(t => t.Value.EnumerateObject()).ToDictionary(p => p.Name.Split('/')[0], p => p.Value);
        var faltam = new List<string>(); var vistas = new HashSet<string>();
        void Ver(string nome)
        {
            if (!libs.TryGetValue(nome, out var l) || !l.TryGetProperty("dependencies", out var deps)) return;
            foreach (var x in deps.EnumerateObject().Where(x => vistas.Add(x.Name))) { if (!avisos.Contains(x.Name)) faltam.Add(x.Name); Ver(x.Name); }
        }
        Ver(libs.Keys.First(k => k.StartsWith("Command")));
        Assert.Contains("NAudio.Core", vistas); // a lista nao pode vir vazia
        Assert.Empty(faltam);
    }
}
