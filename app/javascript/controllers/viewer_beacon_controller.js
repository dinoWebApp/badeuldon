import { Controller } from "@hotwired/stimulus"

// 뷰어 열람 기록 JS 비콘(Q36) — 봇·스캐너의 서버 GET 프리페치로 인한 거짓 열람 알림을
// 막기 위해 브라우저 실행 환경에서만 한 번 POST 요청을 보낸다.
export default class extends Controller {
  static values = {
    url: String,
    token: String,
  }

  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    if (this.sent || !this.hasUrlValue || !this.urlValue) return
    this.sent = true

    const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content
    const headers = { Accept: "application/json" }
    if (csrfToken) headers["X-CSRF-Token"] = csrfToken

    fetch(this.urlValue, {
      method: "POST",
      headers,
      credentials: "same-origin",
    }).catch(() => {})
  }
}
