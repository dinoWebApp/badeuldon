module App
  # 약속(F-PROMISE) 화면 공용 — 청구서 상세 응답·약속 이력 타임라인·대시보드 오늘의 액션 라벨.
  module PromisesHelper
    KIND_LABELS = {
      "this_week" => "이번 주 내에 입금할게요",
      "date_selected" => "입금 예정일 지정",
      "paid_report" => "이미 입금했어요",
      "inquiry" => "문의·이의 있어요",
      "refusal" => "추가 안내 수신 거부"
    }.freeze

    # PROMISE-1·VIEW-7 종류 라벨 — 채무자가 누른 버튼 원문을 U1 화면에서도 그대로 인용한다
    # (누가 무엇으로 응답했는지가 곧 기록이며, 어휘를 이원화하지 않는다 — P1).
    # 미등록 kind가 들어와도 KeyError(500)가 나지 않도록 humanize로 폴백한다(§7 67).
    def promise_kind_label(promise)
      KIND_LABELS.fetch(promise.kind.to_s) { |kind| kind.humanize }
    end
  end
end
