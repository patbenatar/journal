module Api
  # Pages are addressed by date (/api/entries/2026-12-02).
  #   GET  today → laid out on first open (Entries::Open)
  #   GET  a past day with no page → 404 (the client offers "Start a page")
  #   POST any day up to today → lays it out explicitly
  class EntriesController < BaseController
    PAGE_SIZE = 30

    def index
      scope = current_user.entries.includes(:entry_prompts).order(date: :desc)
      scope = scope.where(date: ...parse_date(params[:before])) if params[:before].present?
      entries = scope.limit(PAGE_SIZE).to_a
      render json: {
        entries: entries.map { |e| EntryPresenter.summary(e) },
        has_more: entries.size == PAGE_SIZE
      }
    end

    def show
      date = parse_date(params[:date])
      return render_future if date > current_user.today

      entry = if date == current_user.today
        # Today's renewals follow Settings; past pages keep their snapshot.
        Renewals::Sync.call(entry: Entries::Open.call(user: current_user, date: date))
      else
        current_user.entries.find_by!(date: date)
      end
      # Fresh questions left waiting for ChatGPT past its deadline.
      Prompts::Fallback.call(entry: entry)
      render json: EntryPresenter.full(entry)
    end

    def create
      date = parse_date(params[:date])
      return render_future if date > current_user.today

      render json: EntryPresenter.full(Entries::Open.call(user: current_user, date: date)), status: :created
    end

    def update
      entry = current_user.entries.find_by!(date: parse_date(params[:date]))
      entry.update!(params.expect(entry: [ :notes ]))
      render json: { date: entry.date.iso8601, updated_at: entry.updated_at }
    end

    private

    def render_future
      render json: { error: "future_date" }, status: :unprocessable_content
    end
  end
end
