module Api
  # The user's renewals (Settings → Renewals). Today's page follows these
  # (Renewals::Sync); past pages keep what they had.
  class RenewalsController < BaseController
    def index
      render json: { renewals: current_user.renewals.map { |r| json(r) } }
    end

    def create
      renewal = current_user.renewals.create!(params.expect(renewal: [ :name, :every_n_days, :message, inspirations: [] ]))
      render json: json(renewal), status: :created
    end

    def update
      renewal = current_user.renewals.find(params[:id])
      renewal.update!(params.expect(renewal: [ :name, :every_n_days, :message, :paused_until, inspirations: [] ]))
      render json: json(renewal)
    end

    def destroy
      current_user.renewals.find(params[:id]).destroy!
      head :no_content
    end

    # POST /api/renewals/reorder { ids: [...] }
    def reorder
      ids = Array(params.expect(ids: [])).map(&:to_i)
      renewals = current_user.renewals.where(id: ids).index_by(&:id)
      Renewal.transaction do
        ids.each_with_index { |id, i| renewals[id]&.update_columns(position: i, updated_at: Time.current) }
      end
      index
    end

    private

    def json(renewal)
      {
        id: renewal.id,
        name: renewal.name,
        every_n_days: renewal.every_n_days,
        position: renewal.position,
        inspirations: renewal.inspirations,
        # Words to read (Markdown), opened from the day page.
        message: renewal.message,
        # Paused until this day (the first it's back); nil once it's over.
        paused_until: (renewal.paused_until.iso8601 if renewal.paused_on?(current_user.today)),
        # The next days a now-and-then renewal is due (empty for every day).
        upcoming: renewal.every_day? ? [] : renewal.upcoming(from: current_user.today).map(&:iso8601)
      }
    end
  end
end
