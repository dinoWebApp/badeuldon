# PLAN-5(Q40 — 2026-12-02) — 비로그인 카드 등록 전용 페이지(PC 공동인증서 제약 우회)용
# 24시간·1회용 토큰 테이블. 평문 토큰은 저장하지 않고 SHA-256 해시(token_digest)만 보관한다.
# 외래 키 제약은 기존 테이블 관례대로 두지 않고 모델 연관으로 관리한다.
class CreateCardRegistrationTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :card_registration_tokens do |t|
      t.integer :user_id, null: false
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at

      t.timestamps
    end

    add_index :card_registration_tokens, :user_id
    add_index :card_registration_tokens, :token_digest, unique: true
  end
end
