module Api
  class EntryRenewalsController < BaseController
    # PATCH /api/entry_renewals/:id { entry_renewal: { done: true } } — tick a
    # renewal off (or undo it) on any day's page.
    def update
      row = EntryRenewal.joins(:entry).where(entries: { user_id: current_user.id }).find(params[:id])
      done = ActiveModel::Type::Boolean.new.cast(params.expect(entry_renewal: [ :done ])[:done])
      row.update!(completed_at: done ? (row.completed_at || Time.current) : nil)
      render json: EntryPresenter.renewal(row)
    end
  end
end
