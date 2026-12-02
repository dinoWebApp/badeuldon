import { Controller } from "@hotwired/stimulus"

// PC 요금제 화면 QR 카드 등록 완료 감지 폴링(PLAN-5·Q40).
// 「QR로 카드 등록하기」 클릭 시 24시간·1회용 토큰을 발급받아 QR과 전용 링크를 표시하고,
// 3초마다 GET /app/billing.json을 폴링해 card_registered: true가 오면 완료 안내 표시 후
// 요금제 화면을 새로고침한다.
export default class extends Controller {
  static targets = [
    "intro",
    "startButton",
    "qrPanel",
    "qrImage",
    "urlInput",
    "copyStatus",
    "completedBanner",
    "errorMessage"
  ]

  static values = {
    issueUrl: String,
    statusUrl: String,
    pollInterval: { type: Number, default: 3000 }
  }

  disconnect() {
    this.stopPolling()
    this.clearReloadTimer()
  }

  async start(event) {
    event.preventDefault()
    this.hideError()
    this.setBusy(true)

    try {
      const response = await fetch(this.issueUrlValue, {
        method: "POST",
        headers: {
          "Accept": "application/json",
          "X-CSRF-Token": this.csrfToken()
        },
        credentials: "same-origin"
      })
      const data = await response.json().catch(() => ({}))
      if (!response.ok) {
        this.showError(data.error || "QR 코드를 발급하지 못했습니다. 다시 시도해 주세요.")
        return
      }

      this.qrImageTarget.src = data.qr_data_uri
      this.urlInputTarget.value = data.url
      this.qrPanelTarget.classList.remove("hidden")
      this.startPolling()
    } catch {
      this.showError("네트워크 오류로 QR 코드를 발급하지 못했습니다. 다시 시도해 주세요.")
    } finally {
      this.setBusy(false)
    }
  }

  async copyUrl(event) {
    event.preventDefault()
    const url = this.urlInputTarget.value
    if (!url) return

    try {
      await navigator.clipboard.writeText(url)
      this.showCopyStatus("링크를 복사했습니다.")
    } catch {
      this.urlInputTarget.focus()
      this.urlInputTarget.select()
      this.showCopyStatus("링크를 선택했습니다. 복사해서 휴대폰으로 열어 주세요.")
    }
  }

  startPolling() {
    this.stopPolling()
    this.pollTimer = setInterval(() => this.checkStatus(), this.pollIntervalValue)
  }

  stopPolling() {
    if (this.pollTimer) {
      clearInterval(this.pollTimer)
      this.pollTimer = null
    }
  }

  clearReloadTimer() {
    if (this.reloadTimer) {
      clearTimeout(this.reloadTimer)
      this.reloadTimer = null
    }
  }

  async checkStatus() {
    if (this.checking) return
    this.checking = true

    try {
      const response = await fetch(this.statusUrlValue, {
        headers: { "Accept": "application/json" },
        credentials: "same-origin"
      })
      if (!response.ok) return

      const data = await response.json()
      if (data.card_registered === true) {
        this.handleCompleted()
      }
    } catch {
      // 일시적 네트워크 오류는 다음 폴링 주기에 재시도한다.
    } finally {
      this.checking = false
    }
  }

  handleCompleted() {
    this.stopPolling()
    this.introTarget.classList.add("hidden")
    this.qrPanelTarget.classList.add("hidden")
    this.completedBannerTarget.classList.remove("hidden")

    this.reloadTimer = setTimeout(() => {
      if (window.Turbo && typeof window.Turbo.visit === "function") {
        window.Turbo.visit(window.location.href, { action: "replace" })
      } else {
        window.location.reload()
      }
    }, 1200)
  }

  setBusy(busy) {
    if (this.hasStartButtonTarget) {
      this.startButtonTarget.disabled = busy
    }
  }

  showError(message) {
    this.errorMessageTarget.textContent = message
    this.errorMessageTarget.classList.remove("hidden")
  }

  hideError() {
    this.errorMessageTarget.textContent = ""
    this.errorMessageTarget.classList.add("hidden")
  }

  showCopyStatus(message) {
    if (!this.hasCopyStatusTarget) return

    this.copyStatusTarget.textContent = message
    this.copyStatusTarget.classList.remove("hidden")
  }

  csrfToken() {
    const meta = document.querySelector('meta[name="csrf-token"]')
    return meta ? meta.content : ""
  }
}
