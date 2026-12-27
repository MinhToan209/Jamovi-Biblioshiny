# biblioshiny-ollama

Fork của [bibliometrix](https://github.com/massimoaria/bibliometrix) bổ sung **Ollama** như một AI provider thay thế bên cạnh Google Gemini trong biblioshiny.

## Tính năng mới

- **Dropdown chọn AI Provider**: Settings → Biblio AI → chọn "Google Gemini" hoặc "Ollama (local)"
- **Ollama**: nhập Base URL (mặc định `http://localhost:11434`) + tên model (VD: `llama3.2`, `mistral`, `llama3.2-vision`, ...)
- **Google Gemini**: giữ nguyên như bản gốc
- Tất cả tính năng AI (Biblio AI phân tích biểu đồ, tóm tắt PDF, hỗ trợ trích xuất văn bản) đều hoạt động với cả 2 provider

## Cài đặt

### Yêu cầu

- R >= 4.0
- Ollama (nếu dùng Ollama provider): tải tại [ollama.com](https://ollama.com), sau đó pull model:
  ```bash
  ollama pull llama3.2
  ```

### Cách 1: Cài từ GitHub

```r
# install.packages("remotes")
remotes::install_github("MinhToan209/biblioshiny_ollama")
```

### Cách 2: Cài từ source (đã clone repo)

```bash
git clone git@github.com:MinhToan209/biblioshiny_ollama.git
```

Trong R:
```r
install.packages("path/to/biblioshiny_ollama", repos = NULL, type = "source")
```

### Chạy

```r
library(bibliometrix)
biblioshiny()
```

Vào **Settings → Biblio AI**, chọn provider, nhập thông tin, nhấn **Apply Settings**.

## Cấu trúc thay đổi

| File | Thay đổi |
|------|----------|
| `inst/biblioshiny/biblioAI.R` | Thêm `ollama_ai()`, routing trong `gemini_ai()`, helper functions |
| `inst/biblioshiny/server.R` | Reactive values cho Ollama, settings persistence, call-site updates |
| `inst/biblioshiny/ui.R` | Provider dropdown, conditional Ollama fields |
| `inst/biblioshiny/contentAnalysisServer.R` | Provider-aware status, summary routing |

## Giấy phép

MIT (giống bibliometrix gốc).
