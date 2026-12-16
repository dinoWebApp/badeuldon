# INV-2·Q57 — 원천징수 세율의 단일 출처(DB 없는 모듈). 근거는 소득세법 제129조 개정(2026-12-02 본회의 의결 보도):
# 2027-01-01 이후 지급분은 소득세 2% + 지방소득세 10% = 천분율 22, 그 전 지급분은 천분율 33.
# 세율·기준일이 바뀌면 이 파일만 고친다(청구서 폼 JS·계산기 화면은 이 값을 화면에 내보낸다).
module WithholdingRate
  LEGACY_PER_MILLE = 33
  REDUCED_PER_MILLE = 22
  REDUCED_START_ON = Date.new(2027, 1, 1)
  OPTIONS = [ LEGACY_PER_MILLE, REDUCED_PER_MILLE ].freeze

  class << self
    # 지급일(법 기준)에 적용되는 천분율 — 경계는 2027-01-01.
    def per_mille_for(date)
      (date || Date.current) < REDUCED_START_ON ? LEGACY_PER_MILLE : REDUCED_PER_MILLE
    end

    # 33 → "3.3%", 22 → "2.2%"
    def label(per_mille)
      "#{per_mille / 10}.#{per_mille % 10}%"
    end

    # 폼·계산기의 선택지 라벨 — 33 → "2026년 지급분(3.3%)"
    def option_label(per_mille)
      per_mille == LEGACY_PER_MILLE ? "2026년 지급분(3.3%)" : "2027년 이후 지급분(2.2%)"
    end

    # 계산기의 지급 시기 선택지 — [[지급 연도, 천분율], …] 예) [[2026, 33], [2027, 22]]
    def year_options
      [ [ REDUCED_START_ON.year - 1, LEGACY_PER_MILLE ], [ REDUCED_START_ON.year, REDUCED_PER_MILLE ] ]
    end
  end
end
