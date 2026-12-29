# Contributing / Como participar

**English.** Bug reports, ideas and pull requests are welcome, in English or Portuguese.
- For a bug, tell us the macOS and Windows versions, the Mac model, what you did and what happened. Attach the relevant lines of the logs, and **remove IP addresses and file names you do not want to share**.
- For a larger change, open an issue first so we can agree on the approach.
- To add a language or fix a translation, edit `windows/Idioma.cs` and `mac/Idioma.swift`. The Portuguese text is the key.
- The code uses Portuguese names and comments. Keep changes small and in the style around them.

**Português.** Relatos de erro, ideias e pull requests são bem-vindos, em português ou inglês.
- Para um erro, diga a versão do macOS e do Windows, o modelo do Mac, o que você fez e o que aconteceu. Anexe as linhas do registro que importam e **tire endereços IP e nomes de arquivo que não queira mostrar**.
- Para uma mudança maior, abra uma issue antes, para combinarmos o caminho.
- Para acrescentar um idioma ou corrigir uma tradução, edite `windows/Idioma.cs` e `mac/Idioma.swift`. O texto em português é a chave.
- O código usa nomes e comentários em português. Prefira mudanças pequenas, no estilo do que está em volta.

| Folder / Pasta | |
|---|---|
| `mac/` | Mac app (Swift, Objective-C) |
| `windows/` | Windows app (C#, WinForms, Direct3D 11) |
| `docs/` | Images / Imagens |

## Tests, version and protocol / Testes, versão e protocolo

**English.** Windows: `dotnet test testes`. Mac: `bash mac/testar.sh` (it builds a separate test copy that accepts any password and listens only on that Mac; never distribute it). The version lives only in `VERSAO`. When a message between the two sides changes format, raise `Atual`/`atual` in `Protocolo`, in `windows/Conexao.cs` and `mac/Protocolo.swift`; new messages the other side can ignore do not need it.

**Português.** Windows: `dotnet test testes`. Mac: `bash mac/testar.sh` (compila uma cópia de teste separada, que aceita qualquer senha e só atende naquele Mac; nunca a distribua). A versão fica só em `VERSAO`. Quando uma mensagem entre os dois lados mudar de formato, aumente `Atual`/`atual` em `Protocolo`, em `windows/Conexao.cs` e `mac/Protocolo.swift`; mensagens novas que o outro lado pode ignorar não precisam disso.
