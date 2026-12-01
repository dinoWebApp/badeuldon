import { Controller } from "@hotwired/stimulus"
// 공통 헬퍼는 importmap 이름으로 불러온다 — "./portone_shared" 같은 상대 경로는 다이제스트 경로에서
// 404가 되어 이 컨트롤러가 아예 로드되지 않는다(2026-11-27 운영 결함 — 카드 등록 버튼 무반응).
import { portoneSdkAvailable, buildPortoneCustomer } from "controllers/portone_shared"

// 포트원 카드(자동결제) 빌링키 발급 위젯 호출(F-PLAN — PLAN-5 빌링키).
// UI 접점만 담당한다: 카드 인증 완료 시 위젯이 돌려준 결과(SDK 기본 응답은 billingKey,
// 수동 승인 모드만 billingIssueToken)를 카드 등록 콜백(App::SubscriptionsController#update
// 경유 card_callback)으로 전달하고, 서버가 빌링키를 확정·검증해 구독에 저장한다(PLAN-5
// 2026-12-01 — billingKey 응답 미처리 결함 수정).
//
// KG이니시스 필수 파라미터(B1) — issueId(발급 건 고유 ID, 서버 채번 UUID)·issueName·
// customer.fullName은 항상, phoneNumber는 PC 발급에서 필수(모바일은 선택), offerPeriod는
// 모바일 발급에서 필수(PC는 선택 — 월 구독이므로 항상 전달). redirectUrl(C2)은 반환값 방식의
// 모바일 결제창 미표시 제약을 해소한다. SDK 리다이렉트는 응답 필드명 그대로 쿼리로 전달하므로
// 콜백이 billingKey·billingIssueToken 파라미터를 수용하면 호환된다.
export default class extends Controller {
  static values = {
    storeId: String,
    channelKey: String,
    customerId: String,
    callbackUrl: String,
    customerName: String,
    customerPhone: String,
    customerEmail: String,
    issueId: String
  }

  async register(event) {
    event.preventDefault() // 위젯 호출로 흐름을 대체한다 — 폼·링크 전송은 없다.
    if (!portoneSdkAvailable()) return // SDK 미로드(테스트 환경) — 서버 동작 무영향

    const customer = {
      customerId: this.customerIdValue,
      ...buildPortoneCustomer({
        fullName: this.customerNameValue,
        phone: this.customerPhoneValue,
        email: this.customerEmailValue, // KG이니시스 빌링키 발급 — 필수(REQUIRED)
        requireEmail: true
      })
    }

    const response = await PortOne.requestIssueBillingKey({
      storeId: this.storeIdValue,
      channelKey: this.channelKeyValue,
      billingKeyMethod: "CARD",
      issueId: this.issueIdValue, // KG이니시스 필수 — 발급 건 고유 ID(ASCII)
      issueName: "받을돈 정기결제 등록", // KG이니시스 필수 — 발급 주문 명
      customer,
      offerPeriod: { interval: "1m" }, // KG이니시스 모바일 발급 필수 — 월 구독 제공 주기
      redirectUrl: this.callbackUrlValue // C2 — 페이지 이동 방식(모바일 결제창 표시 보장)
    })
    if (response == null) return

    if (response.code !== undefined) {
      window.alert(`카드 등록이 완료되지 않았습니다 (${response.message ?? response.code})`)
      return
    }

    // 리다이렉트가 일어나지 않은 환경(PC 위젯이 Promise로 응답한 경우)의 폴백 — SDK 기본
    // 응답은 billingKey, 수동 승인 모드만 billingIssueToken(PLAN-5 2026-12-01). 토큰 우선으로
    // 응답 필드명 그대로 쿼리에 실어 서버로 전달한다.
    if (response.billingIssueToken) {
      window.location.href = `${this.callbackUrlValue}?billingIssueToken=${encodeURIComponent(response.billingIssueToken)}`
    } else if (response.billingKey && response.billingKey !== "NEEDS_CONFIRMATION" && response.billingKey !== "undefined") {
      window.location.href = `${this.callbackUrlValue}?billingKey=${encodeURIComponent(response.billingKey)}`
    } else {
      window.alert("카드 등록 결과를 확인할 수 없습니다")
    }
  }
}
