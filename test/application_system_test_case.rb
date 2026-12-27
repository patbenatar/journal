require "test_helper"
require "capybara/selenium/driver_specializations/chrome_driver"

# Capybara 3.40 resets sessions with CDP Storage.clearDataForOrigin(origin: "*"),
# which current Chrome (GitHub runners) rejects as an invalid URL. Clear the
# cookies directly instead (the app keeps no other browser storage).
module ChromeResetWithoutWildcardOrigin
  def execute_cdp(cmd, **args)
    return @browser.manage.delete_all_cookies if cmd == "Storage.clearDataForOrigin" && args[:origin] == "*"

    super
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetWithoutWildcardOrigin)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Headless Chromium at an iPhone-sized viewport (Chromium + chromedriver are
  # installed in Dockerfile.dev).
  Capybara.register_driver :headless_chromium do |app|
    options = Selenium::WebDriver::Chrome::Options.new
    options.binary = "/usr/bin/chromium" if File.exist?("/usr/bin/chromium")
    %w[--headless=new --no-sandbox --disable-dev-shm-usage --disable-gpu --window-size=430,932 --force-prefers-reduced-motion].each { |a| options.add_argument(a) }
    driver_opts = { browser: :chrome, options: options }
    if File.exist?("/usr/bin/chromedriver")
      driver_opts[:service] = Selenium::WebDriver::Chrome::Service.new(path: "/usr/bin/chromedriver")
    end
    Capybara::Selenium::Driver.new(app, **driver_opts)
  end

  driven_by :headless_chromium
  Capybara.default_max_wait_time = 5
  # Icon buttons and borderless writing areas are labelled with aria-label.
  Capybara.enable_aria_label = true
  parallelize(workers: 1)

  # Jobs (prompt generation) run inline so the browser sees their outcome.
  setup { ActiveJob::Base.queue_adapter = :inline }

  def sign_in_as(user)
    visit new_user_session_path
    # The session reset only clears cookies; the day view lives in localStorage.
    page.execute_script("localStorage.clear()")
    fill_in "Email", with: user.email
    fill_in "Password", with: PASSWORD
    click_on "Sign in"
    assert_no_current_path new_user_session_path, wait: Capybara.default_max_wait_time
  end

  # Brings a stacked day card up to the open spot (no-op if it's already open).
  def open_card(selector)
    card = find(selector, match: :first)
    card.click if card[:"data-state"] == "stacked"
    assert_selector "#{selector}:not([data-state=stacked])"
  end

  # Settings: opens a question's or renewal's own page from its row.
  def open_setting(text)
    find("[data-testid=template-row], [data-testid=renewal-setting]", text: text, match: :first).click
    assert_selector "[data-testid=settings-back]"
  end

  def back_to_settings
    find("[data-testid=settings-back]").click
    assert_selector "[data-testid=fixed-templates]"
  end

  # Past days and Settings live behind the round menu button in the corner.
  def go_to(label)
    find("[data-testid=nav-pebble]").click
    within("[data-testid=nav-menu]") { click_on label }
  end

  def assert_saved
    # The indicator fades out a moment after saving; its status stays in the DOM.
    assert_selector "[data-testid=save-status][data-status=saved]", visible: :all, wait: 8
  end
end
