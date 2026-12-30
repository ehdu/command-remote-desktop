# Publishing a version

For the maintainer. The `.exe` is built by GitHub; the `.pkg` is built by hand, because its certificate lives only on the maintainer's Mac.

1. Set the number in `VERSION` and describe the version in `CHANGELOG.md` and `docs/pt-BR/CHANGELOG.md`.
2. Once CI passes on `main`: `git tag v0.0.0 && git push origin v0.0.0`, with the right number. GitHub builds the `.exe` and leaves a **draft** release.
3. On the Mac that holds the certificate, on the same commit: `bash mac/package.sh`. Add the `.pkg` to the draft.
4. Try both files, then publish the draft. Only then do the apps tell people about it.
