module App
  # SEC-4 — 데이터 내보내기(회원별 CSV): GET /app/exports/invoices.csv·payments.csv·message_logs.csv
  class ExportsController < App::BaseController
    def show
      kind = params.expect(:kind)
      csv = Exports::CsvService.call(user: Current.user, kind: kind)
      send_data csv, filename: "badeuldon-#{kind}-#{Date.current.strftime('%Y%m%d')}.csv",
                type: "text/csv; charset=utf-8", disposition: "attachment"
    rescue Exports::UnknownKind
      head :not_found
    end
  end
end
