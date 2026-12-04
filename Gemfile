source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Rails i18n 한국어 번역 사전 (헤더·날짜·속성명 기본번역 — ko locale, T2)
gem "rails-i18n", "~> 8.0"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# F-ADMIN — 관리자 2FA(TOTP, AUTH-7.1 · EXT-2 내부 구현) + QR 프로비저닝 이미지
gem "rotp"
gem "rqrcode"

# PAY-6 — 수금완료 증빙 PDF 생성(결정 기록 Q17 — Prawn+Pretendard OTF 번들, 순수 Ruby)
gem "prawn", "~> 2.5"
# PAY-6 — PDF 표 레이아웃(Prawn 2.x부터 표는 별도 gem — prawn-table)
gem "prawn-table"

# BLOG-5(ADMIN-10) — 블로그 본문 마크다운 렌더(Q18 — kramdown + Rails HTML sanitizer allowlist)
gem "kramdown"

# TAX-1(§6.19 EXT) — 바로빌 전자세금계산서 SOAP API 클라이언트. Ruby SDK 부재로 SOAP 직접
# 래퍼(BaroBill::ClientService)가 사용한다. nokogiri·httpi 등 의존은 bundler가 따라온다.
gem "savon"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# 2.x는 mini_magick·ruby-vips를 번들 의존성에 두지 않는다 — variant를 쓰게 되면 processor 젬을 직접 추가할 것
# (2026-12-04 보안: GHSA-jm85-wxjw-3vv5·GHSA-v99p-m5vm-fqqc Critical 2건이 2.0.3 미만에 영향)
gem "image_processing", "~> 2.0"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
  # PDF 텍스트 검증용 — 순수 Ruby(pdftotext/poppler 환경 의존 제거, CI Linux 빈 출력 실측)
  gem "pdf-reader", require: false
end
