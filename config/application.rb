require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Badeuldon
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # 이미지 variant(리사이즈·변환)를 쓰지 않는다 — 8.1 기본값은 :vips라서 처리 젬(ruby-vips)이 없으면 부팅마다 경고가 찍힌다.
    # 끈 상태에서는 variant 호출 시 변환 없는 원본이 돌아오고, 이미지 가로·세로 분석(blob 메타데이터)도 하지 않는다(쓰는 곳 없음).
    # 다시 쓰려면 이 줄을 지우고 Gemfile에 gem "ruby-vips"(분석)·gem "image_processing"(variant)를 추가할 것 — libvips는 Dockerfile에 이미 있다.
    config.active_storage.variant_processor = :disabled

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # TIME-1: 모든 일정·발송 기준 시간대는 KST 고정 (PRD §6.17)
    config.time_zone = "Seoul"

    # ko locale: 한국 서비스 — 기본 로케일 ko, 헤더·날짜·속성명 기본번역은 rails-i18n 사전에 위임
    config.i18n.available_locales = [ :en, :ko ]
    config.i18n.default_locale = :ko
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
