require "test_helper"

# TAX-4 — 운영 배포 설정의 전자세금계산서 스위치 가드. 테스트 환경은 스위치를 기본 켬으로
# 올리므로(test_helper) deploy.yml 값이 실수로 "false"로 돌아가도 다른 테스트가 잡지 못한다 —
# 운영만 랜딩 소개와 어긋나게 "준비 중"으로 잠긴다. 스위치를 걷을 때(TAX-4 — 바로빌 운영이
# 안정되면) 이 테스트도 함께 삭제한다.
# 아래 두 가드(ARCHITECTURE_CONVENTION §11.3)는 운영에서 잡을 처리하는 프로세스가 없거나(스위치 꺼짐)
# 두 벌로 돌게 되는(job role과 공존) 실수를 막는다 — 어느 쪽이든 자동 테스트는 전부 통과한다.
class DeployEnvTest < ActiveSupport::TestCase
  test "운영 배포 설정은 전자세금계산서 스위치를 켠다 (TAX-4 — 2026-12-08 켬)" do
    deploy = YAML.safe_load(File.read(Rails.root.join("config/deploy.yml")),
                            permitted_classes: [], aliases: true)

    assert_equal "true", deploy.dig("env", "clear", "TAX_INVOICE_ENABLED"),
                 'deploy.yml env.clear의 TAX_INVOICE_ENABLED이 "true"여야 한다 — ' \
                 "끄려면 운영 노트(TAX-4)대로 미결제 세금계산서 주문부터 확인한다"
  end

  test "운영 배포 설정은 잡을 웹 컨테이너 안에서 돌린다 (SOLID_QUEUE_IN_PUMA·Puma 플러그인)" do
    deploy = load_deploy

    assert_equal "true", deploy.dig("env", "clear", "SOLID_QUEUE_IN_PUMA"),
                 'deploy.yml env.clear의 SOLID_QUEUE_IN_PUMA이 "true"여야 한다 — ' \
                 "꺼져 있으면 잡을 처리하는 프로세스가 없다"
    assert_includes File.read(Rails.root.join("config/puma.rb")),
                    'plugin :solid_queue if ENV["SOLID_QUEUE_IN_PUMA"]',
                    "config/puma.rb에 solid_queue 플러그인 줄이 있어야 한다"
  end

  test "운영 배포 설정에는 job role이 없다 — 웹 안의 잡과 공존하면 잡이 두 벌로 돈다" do
    deploy = load_deploy

    assert_equal [ "web" ], deploy.fetch("servers").keys,
                 "deploy.yml servers에는 web role만 있어야 한다 — job role은 주석 상태로 둔다"
  end

  test "운영 배포 설정에는 GA4 측정 ID 자리가 있다 (GA4 — 빈 값이면 태그 미출력)" do
    deploy = load_deploy

    assert deploy.dig("env", "clear").key?("GA_MEASUREMENT_ID"),
           "deploy.yml env.clear에 GA_MEASUREMENT_ID 키가 있어야 한다 — " \
           "운영자가 GA4 속성을 만든 뒤 G- ID를 채운다(빈 값이면 태그를 출력하지 않는다)"
  end

  private

  def load_deploy
    YAML.safe_load(File.read(Rails.root.join("config/deploy.yml")), permitted_classes: [], aliases: true)
  end
end
