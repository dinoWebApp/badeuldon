# TAX-4 — 운영 준비 게이트(Rails.application.config.x.tax_invoice_enabled) 테스트 토글 헬퍼.
# 초기자(config/initializers/tax_invoice.rb)는 부팅 시 ENV["TAX_INVOICE_ENABLED"] == "true"만
# 켜짐으로 고정하기 때문에(fail-closed) 테스트 환경의 부팅 기본값은 꺼짐이다. 그런데 기존
# 세금계산서 테스트 대부분은 켜짐을 전제로 하므로 test_helper.rb의 ActiveSupport::TestCase
# setup에서 기본 켬으로 올리고, 꺼짐이 필요한 케이스는 with_tax_invoice_feature(false) 블록으로
# 격리한다. 값은 ensure로 복원한다 — 블록 종료·예외 어느 경로든 원래 값으로 되돌아간다.
module TaxInvoiceFeatureHelper
  # 블록 동안만 스위치를 바꾼다 — 블록 종료(예외 포함) 시 원래 값으로 복원한다.
  def with_tax_invoice_feature(enabled)
    original = Rails.application.config.x.tax_invoice_enabled
    Rails.application.config.x.tax_invoice_enabled = enabled
    yield
  ensure
    Rails.application.config.x.tax_invoice_enabled = original
  end

  # TAX-1 ⑪(Q55) — "발행 가능한 거래처" 전제를 드러내는 헬퍼. 세금계산서 발행에는 거래처
  # 대표자명·사업장 주소가 필수다(바로빌 -11203 거절). 픽스처 거래처는 이 두 값을 갖지 않으므로
  # 발행 경로의 테스트가 setup에서 이 헬퍼로 전제를 채운다. 리시버를 그대로 돌려준다(체이닝용).
  def complete_client_tax_info!(client)
    client.update!(ceo_name: "홍거래", corp_addr: "서울시 중구 세종대로 110")
    client
  end

  # TAX-1 ⑪(Q55) — 거래처 정보 미입력(대표자명·주소 공백)을 만든다. 블록 안에서만 비우고
  # 원래 값으로 복원한다(예외 경로 포함).
  def with_client_tax_info_incomplete(client)
    original = client.slice(:ceo_name, :corp_addr)
    client.update!(ceo_name: nil, corp_addr: nil)
    yield
  ensure
    client.update!(ceo_name: original[:ceo_name], corp_addr: original[:corp_addr])
  end
end
