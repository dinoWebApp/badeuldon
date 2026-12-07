require "test_helper"

# ADMIN-8 · ADMIN-9 — App::TicketsController 정식 컨트롤러 테스트(W-2 정식화).
# 작성 303·검증 실패 422·FAQ 선노출·소유 스코프 404·추가 질문(closed 거부 alert)·
# 분류 화이트리스트 밖 etc 귀속·rate_limit 미검증(429 — 실 스토어 주입 필요·격리 노트는
# 03_implementation §3-b 및 05_review §4-2 참조).
class App::TicketsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:gamma)
    sign_in_as @user
  end

  test "작성 성공 — 303 상세로 리다이렉트·open (ADMIN-8)" do
    assert_difference -> { Ticket.count }, 1 do
      post app_tickets_path, params: { ticket: { category: "billing", title: "결제 문의", body: "카드 등록 오류" } }
    end
    assert_response :see_other
    ticket = Ticket.last
    assert_redirected_to app_ticket_path(ticket)
    assert ticket.open?
    assert ticket.billing?
  end

  test "작성 화면에 FAQ가 선노출된다 (ADMIN-9)" do
    get new_app_ticket_path
    assert_response :success
    assert_match "자주 묻는 질문", response.body
  end

  test "제목 오류의 alert은 제목 안내 문구만 보이고 연관·본문 문구가 섞이지 않는다 (§7 79)" do
    assert_no_difference -> { Ticket.count } do
      post app_tickets_path, params: { ticket: { category: "bug", title: "", body: "본문은 있다" } }
    end
    assert_response :unprocessable_entity

    alert = assert_select "[role='alert']"
    assert_includes response.body, "제목을 입력해 주세요."
    assert_not_includes response.body, "올바르지 않은 값입니다"
    assert_not_includes response.body, "내용을 입력해 주세요"
  end

  test "검증 실패 — 422 재렌더·오류 문구 노출·티켓 생성 안 됨 (응답 전략)" do
    assert_no_difference -> { Ticket.count } do
      post app_tickets_path, params: { ticket: { category: "bug", title: "", body: "" } }
    end
    assert_response :unprocessable_entity
    assert_select "[role='alert']", count: 1
  end

  test "본문 2,001자·제목 101자는 422 (ADMIN-8 상한)" do
    post app_tickets_path, params: { ticket: { category: "bug", title: "a" * 101, body: "본문" } }
    assert_response :unprocessable_entity

    post app_tickets_path, params: { ticket: { category: "bug", title: "제목", body: "a" * 2_001 } }
    assert_response :unprocessable_entity
  end

  test "분류 화이트리스트 밖 값은 etc로 귀속된다 (enum ArgumentError 방지)" do
    post app_tickets_path, params: { ticket: { category: "hacking", title: "이상한 분류", body: "본문" } }
    assert_response :see_other
    assert Ticket.last.etc?
  end

  test "상세 — 본인 티켓은 200·스레드 발화 및 ticket[body] 추가 질문 폼 노출" do
    ticket = Ticket.create!(user: @user, title: "내 문의")
    ticket.ticket_messages.create!(sender: :user, body: "최초 문의")

    get app_ticket_path(ticket)
    assert_response :success
    assert_match "최초 문의", response.body
    assert_select "textarea[name='ticket[body]']", count: 1
  end

  test "타인 티켓 상세는 404 — 소유 스코프 (격리)" do
    foreign = Ticket.create!(user: users(:delta), title: "타인 문의")

    get app_ticket_path(foreign)
    assert_response :not_found
  end

  test "추가 질문 — 303·발화 추가·answered 티켓은 open 복귀 (ADMIN-8)" do
    ticket = Ticket.create!(user: @user, title: "재질문", status: :answered)

    assert_difference -> { TicketMessage.count }, 1 do
      post follow_up_app_ticket_path(ticket), params: { ticket: { body: "추가 질문입니다" } }
    end
    assert_response :see_other
    assert ticket.reload.open?
  end

  test "closed 티켓 추가 질문은 거부 — alert 안내·발화 불변 (ADMIN-8)" do
    ticket = Ticket.create!(user: @user, title: "종료된 문의", status: :closed)

    assert_no_difference -> { TicketMessage.count } do
      post follow_up_app_ticket_path(ticket), params: { ticket: { body: "재개" } }
    end
    assert_response :see_other
    assert_redirected_to app_ticket_path(ticket)
    assert_includes flash[:alert], "종료된 문의"
  end

  test "비로그인 작성은 로그인 화면으로 리다이렉트 (AUTH-1)" do
    reset! # 세션 해제 — 비로그인 재현
    post app_tickets_path, params: { ticket: { category: "etc", title: "t", body: "b" } }
    assert_redirected_to new_session_path
  end

  test "시간당 5회 초과 작성은 429와 함께 안내 문구·폼을 렌더한다 (ADMIN-8)" do
    store = App::TicketsController.cache_store
    store.define_singleton_method(:increment) { |*_args, **_kwargs| 6 }
    begin
      post app_tickets_path, params: { ticket: { category: "etc", title: "문의 6", body: "내용 6" } }
    ensure
      store.singleton_class.remove_method(:increment)
    end

    assert_response :too_many_requests
    assert_match "1시간에 5건까지 문의를 올릴 수 있습니다. 잠시 뒤 다시 시도해 주세요.", response.body
    assert_select "form[action='#{app_tickets_path}']", count: 1
  end
end
