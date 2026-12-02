require "test_helper"

module Solapi
  class ApiErrorTest < ActiveSupport::TestCase
    test "HTTP_400이면서 동일 수신번호·rate·too many 메시지면 rate_limited?가 참이다 (Q38)" do
      korean = ApiError.new(status: 400, code: "HTTP_400",
                            message: "동일 수신번호로 단시간 내 너무 많은 요청이 발생했습니다")
      rate_msg = ApiError.new(status: 400, code: "HTTP_400", message: "Rate limit exceeded")
      too_many = ApiError.new(status: 400, code: "HTTP_400", message: "Too Many Requests")

      assert_predicate korean, :rate_limited?
      assert_predicate rate_msg, :rate_limited?
      assert_predicate too_many, :rate_limited?
      assert_not korean.retryable?
    end

    test "HTTP_400 다른 메시지나 TIMEOUT은 rate_limited?가 거짓이다 (Q38)" do
      bad_template = ApiError.new(status: 400, code: "HTTP_400", message: "템플릿 변수가 일치하지 않습니다")
      timeout_error = ApiError.new(status: nil, code: "TIMEOUT", message: "rate check timed out")
      connection_error = ApiError.new(status: nil, code: "CONNECTION", message: "too many redirects")

      assert_not bad_template.rate_limited?
      assert_not bad_template.retryable?
      assert_not timeout_error.rate_limited?
      assert_predicate timeout_error, :retryable?
      assert_not connection_error.rate_limited?
      assert_predicate connection_error, :retryable?
      assert_equal %w[ TIMEOUT CONNECTION ], ApiError::RETRYABLE_CODES
    end

    test "ApiError::RateLimit은 ApiError의 서브클래스다" do
      err = ApiError::RateLimit.new(status: 400, code: "HTTP_400", message: "동일 수신번호 제한")

      assert_kind_of ApiError, err
      assert_predicate err, :rate_limited?
    end
  end
end
