using System.Diagnostics;
using System.Text.Json;

namespace CommandRemoteDesktop;

/// Aviso de versao nova: pergunta ao GitHub no maximo uma vez por dia. So avisa e abre a pagina; nunca baixa nem instala nada.
/// A pergunta nao leva nenhum dado deste computador nem dos Macs. Da para desligar em Avancado.
static class Novidade
{
    const string Projeto = "ehdu/command-remote-desktop";
    static readonly TimeSpan Intervalo = TimeSpan.FromDays(1);

    /// A versao nova, ou null. `ler` devolve a resposta do GitHub; null = nao deu, e tenta de novo amanha.
    public static async Task<string?> Procurar(string atual, DateTime agora, Func<Task<string?>> ler)
    {
        var c = Config.Ler();
        if (!c.AvisarVersao) return null;
        // Relogio que voltou no tempo nao pode calar o aviso para sempre.
        if (c.VersaoConsultada > agora || agora - c.VersaoConsultada >= Intervalo)
        {
            var veio = Numero(await ler());
            c = Config.Ler(); // enquanto esperava, outra janela pode ter gravado
            if (!c.AvisarVersao) return null;
            c.VersaoConsultada = agora;
            if (veio != null) c.VersaoVista = veio;
            c.Gravar();
        }
        return Version.TryParse(c.VersaoVista, out var nova) && Version.TryParse(atual, out var esta) && nova > esta ? c.VersaoVista : null;
    }

    /// {"tag_name":"v0.0.21"} -> "0.0.21". Qualquer outra coisa e ignorada: o texto vai parar na tela.
    public static string? Numero(string? json)
    {
        if (json == null) return null;
        try
        {
            using var d = JsonDocument.Parse(json);
            if (d.RootElement.ValueKind != JsonValueKind.Object || !d.RootElement.TryGetProperty("tag_name", out var t) || t.ValueKind != JsonValueKind.String) return null;
            return Version.TryParse(t.GetString()!.TrimStart('v'), out var v) && v.Build >= 0 && v.Revision < 0 ? v.ToString(3) : null;
        }
        catch (JsonException) { return null; }
    }

    public static async Task<string?> PerguntarAoGitHub()
    {
        try
        {
            using var h = new HttpClient { Timeout = TimeSpan.FromSeconds(10), MaxResponseContentBufferSize = 1_000_000 };
            h.DefaultRequestHeaders.UserAgent.ParseAdd("CommandRemoteDesktop"); // o GitHub exige um nome
            return await h.GetStringAsync($"https://api.github.com/repos/{Projeto}/releases/latest");
        }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException) { Registro.Escrever("versao nova: " + e.Message); return null; }
    }

    /// Endereco fixo, e nao um que veio da resposta.
    public static void AbrirPagina()
    {
        try { Process.Start(new ProcessStartInfo($"https://github.com/{Projeto}/releases/latest") { UseShellExecute = true })?.Dispose(); }
        catch (System.ComponentModel.Win32Exception e) { Registro.Escrever("versao nova: " + e.Message); }
    }
}
