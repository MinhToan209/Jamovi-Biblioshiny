# Biblio AI Configuration

jBibliometrix bundles the customized `bibliometrix` source from
`MinhToan209/biblioshiny_ollama`, including its Ollama-enabled Biblio AI
implementation. The Jamovi module intentionally does **not** expose Ollama
URL/model fields, probe Ollama, or report Ollama status.

After clicking **Open Biblioshiny**, configure Biblio AI in the Biblioshiny web
application's own **Biblio AI** settings. This is the authoritative place to
choose the provider, endpoint, model, and provider-specific settings.

The module does not start or install Ollama, download models, pass Ollama
values through launcher arguments, or store/report Ollama credentials.
Biblioshiny remains usable for normal bibliometric analysis when Ollama is
unavailable; only Biblio AI features requiring that provider are affected.

The bundled source is pinned to commit
`56574a42cf60dcce5a8cec848f3210b4fe73c146`; see
[UPSTREAM_CHANGES.md](UPSTREAM_CHANGES.md).
