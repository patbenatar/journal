# The JSON shapes for journal pages, shared by every API endpoint.
module EntryPresenter
  module_function

  def full(entry)
    {
      date: entry.date.iso8601,
      notes: entry.notes,
      updated_at: entry.updated_at,
      prompts: entry.entry_prompts.map { |p| prompt(p) },
      renewals: entry.entry_renewals.map { |r| renewal(r) }
    }
  end

  def renewal(row)
    {
      id: row.id,
      name: row.name,
      inspiration: row.inspiration.presence,
      message: row.message.presence,
      every_n_days: row.every_n_days,
      done: row.done?,
      completed_at: row.completed_at
    }
  end

  def prompt(prompt)
    prompt.slice(:id, :kind, :status, :source, :body, :response, :position, :completed_at).merge(message: prompt.message.presence, done: prompt.done?)
  end

  def summary(entry)
    prompts = entry.entry_prompts.to_a
    texts = entry.written_texts
    {
      date: entry.date.iso8601,
      answered: prompts.count(&:answered?),
      total: prompts.size,
      has_notes: entry.notes.strip.present?,
      excerpt: texts.first.to_s.squish.truncate(160),
      words: texts.sum { |t| t.split.size }
    }
  end
end
