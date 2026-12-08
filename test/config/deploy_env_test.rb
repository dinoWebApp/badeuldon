require "test_helper"

# TAX-4 — 운영 배포 설정의 전자세금계산서 스위치 가드. 테스트 환경은 스위치를 기본 켬으로
# 올리므로(test_helper) deploy.yml 값이 실수로 "false"로 돌아가도 다른 테스트가 잡지 못한다 —
# 운영만 랜딩 소개와 어긋나게 "준비 중"으로 잠긴다. 스위치를 걷을 때(TAX-4 — 바로빌 운영이
# 안정되면) 이 테스트도 함께 삭제한다.
class DeployEnvTest < ActiveSupport::TestCase
  test "운영 배포 설정은 전자세금계산서 스위치를 켠다 (TAX-4 — 2026-12-08 켬)" do
    deploy = YAML.safe_load(File.read(Rails.root.join("config/deploy.yml")),
                            permitted_classes: [], aliases: true)

    assert_equal "true", deploy.dig("env", "clear", "TAX_INVOICE_ENABLED"),
                 'deploy.yml env.clear의 TAX_INVOICE_ENABLED이 "true"여야 한다 — ' \
                 "끄려면 운영 노트(TAX-4)대로 미결제 세금계산서 주문부터 확인한다"
  end
end
