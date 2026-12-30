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

## Publishing a version / Publicar uma versão

**English.**
1. Set the number in `VERSAO` and in both READMEs, and describe the version in `CHANGELOG.md`.
2. Once CI passes on `main`: `git tag v0.0.0 && git push origin v0.0.0`, with the right number. GitHub builds the `.exe` and leaves a **draft** release.
3. On the Mac that holds the certificate, on the same commit: `bash mac/empacotar.sh`. Add the `.pkg` to the draft.
4. Try both files, then publish the draft. Only then do the apps tell people about it.

**Português.**
1. Ponha o número em `VERSAO` e nos dois READMEs, e descreva a versão no `CHANGELOG.md`.
2. Com o CI verde na `main`: `git tag v0.0.0 && git push origin v0.0.0`, com o número certo. O GitHub gera o `.exe` e deixa um **rascunho** de release.
3. No Mac que tem o certificado, no mesmo commit: `bash mac/empacotar.sh`. Junte o `.pkg` ao rascunho.
4. Experimente os dois arquivos e publique o rascunho. Só então os apps avisam as pessoas.
