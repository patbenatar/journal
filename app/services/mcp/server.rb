module Mcp
  # The Journal MCP server (JSON-RPC over streamable HTTP, JSON responses), for
  # the user's ChatGPT. It writes their fresh questions using what ChatGPT
  # remembers about them, and reads what they've written when they ask it to.
  #
  #   get_todays_questions    (read)  today's open fresh-question slots, with
  #                                   their instructions, and recent questions
  #   submit_todays_questions (write) fills those slots (Prompts::Submit)
  #   get_journal_questions   (read)  every question assigned on a range of
  #                                   days, answered or not (Prompts::History)
  #   update_question_message (write) one question's message, nothing else
  #                                   (Prompts::UpdateMessage)
  #   list_journal_pages      (read)  days with writing, newest first
  #   read_journal_pages      (read)  the questions and answers of a range of days
  #   search_journal          (read)  finds words in answers and notes
  class Server
    PROTOCOL_VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26].freeze
    RECENT_DAYS = 30
    MAX_READ_DAYS = 31

    DATE = { type: "string", format: "date", description: "A date as YYYY-MM-DD." }.freeze
    READ_ONLY = { readOnlyHint: true, openWorldHint: false }.freeze

    TOOLS = [
      {
        name: "get_todays_questions",
        title: "Get today's journal questions",
        description: "Returns today's open fresh-question slots in the user's private journal, each with the user's instructions for what that question should explore, plus the questions they already get every day and the fresh questions from recent days (don't repeat those). Call this before submit_todays_questions. It also shows whether today's questions were already submitted: a slot whose written_by is \"chatgpt\" holds a question you submitted, so call it again to check a submission whose reply you didn't get.",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
        outputSchema: {
          type: "object",
          properties: {
            date: { type: "string", format: "date" },
            weekday: { type: "string" },
            open_slots: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  slot: { type: "integer" },
                  slot_id: { type: [ "integer", "null" ], description: "The slot's stable id: the same fresh-question setting has the same slot_id every day, whatever its order. Matches slot_id in get_journal_questions." },
                  question_id: { type: "integer", description: "The id of the question in this slot today, for update_question_message." },
                  instructions: { type: "string" },
                  current_question: { type: "string" },
                  current_message: { type: "string", description: "The message submitted with current_question, if any." },
                  written_by: { type: "string", enum: %w[chatgpt journal], description: "Who wrote current_question: \"chatgpt\" means a submission already landed." }
                },
                required: %w[slot instructions]
              }
            },
            submitted_today: { type: "boolean", description: "True once submit_todays_questions has saved questions for today." },
            added_questions: {
              type: "array",
              description: "Questions you've added to today's page with add_todays_questions (not their answers).",
              items: {
                type: "object",
                properties: {
                  question_id: { type: "integer" },
                  question: { type: "string" },
                  message: { type: "string", description: "Its message, if any." },
                  answered: { type: "boolean" }
                },
                required: %w[question_id question answered]
              }
            },
            answered_fresh_questions: { type: "integer" },
            everyday_questions: { type: "array", items: { type: "string" } },
            recent_fresh_questions: { type: "array", items: { type: "string" } },
            note: { type: "string" }
          },
          required: %w[date open_slots submitted_today]
        },
        annotations: { readOnlyHint: true, openWorldHint: false }
      },
      {
        name: "submit_todays_questions",
        title: "Submit today's journal questions",
        description: "Writes today's fresh journaling questions into the user's journal: one question per open slot from get_todays_questions, in the same order. Write each as a single warm, specific question or invitation (at most two sentences, second person), following that slot's instructions and grounded in what you know about the user's life right now, without quoting it back or sounding clinical. " \
                     "A question can carry a message: more to read about it, in Markdown (a short passage, a few ideas to start from, a quote), which the user opens from the question's card. Give one only when it helps; pass the question as an object with question and message for that. " \
                     "To carry an unanswered question forward from an earlier day (see get_journal_questions), pass the same question with carried_from set to its question_id: it keeps the day it was first asked, and its message unless you give one. To put a question in a particular slot, give that slot's slot_id. " \
                     "It's safe to retry: it only fills slots the user hasn't started answering, and submitting again replaces your earlier questions rather than adding more. " \
                     "Success is status \"saved\" with the date and how many were saved; anything else means nothing was saved, and the message says why.",
        inputSchema: {
          type: "object",
          properties: {
            questions: {
              type: "array", minItems: 1, maxItems: 10,
              items: {
                anyOf: [
                  { type: "string", maxLength: Prompts::Submit::MAX_LENGTH },
                  {
                    type: "object",
                    properties: {
                      question: { type: "string", maxLength: Prompts::Submit::MAX_LENGTH },
                      message: { type: "string", maxLength: Prompts::Submit::MAX_MESSAGE_LENGTH, description: "More to read about the question, in Markdown (# headings, - lists, **bold**, > quotes). Optional." },
                      slot_id: { type: "integer", description: "Fill this open slot (its slot_id from get_todays_questions). Optional: questions without one fill the remaining open slots in order." },
                      carried_from: { type: "integer", description: "The question_id of an earlier day's question this one carries forward (from get_journal_questions). It keeps the day that question was first asked, and its message when you leave message out. Optional." }
                    },
                    required: [ "question" ],
                    additionalProperties: false
                  }
                ]
              },
              description: "One question per open slot, in slot order: a string, or { question, message, slot_id, carried_from } to give it more to read, put it in a particular slot or carry it forward."
            }
          },
          required: [ "questions" ],
          additionalProperties: false
        },
        outputSchema: {
          type: "object",
          properties: {
            status: { type: "string", enum: %w[saved not_saved], description: "\"saved\" means the questions are on today's page." },
            date: { type: "string", format: "date", description: "The day the questions were saved to." },
            saved: { type: "integer", description: "How many questions were saved." },
            slots: { type: "array", items: { type: "integer" }, description: "The slots that were filled." },
            slot_ids: { type: "array", items: { type: [ "integer", "null" ] }, description: "The stable slot_id of each filled slot, in the same order as slots." },
            question_ids: { type: "array", items: { type: "integer" }, description: "The question_id of each saved question, in the same order as slots: read them back with get_journal_questions." },
            not_saved: { type: "array", items: { type: "string" }, description: "Questions beyond the open slots, which weren't saved." },
            message: { type: "string" }
          },
          required: %w[status date saved message]
        },
        annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false }
      },
      {
        name: "add_todays_questions",
        title: "Add questions to today's journal page",
        description: "Adds extra questions to the end of today's page in the user's private journal, as the user can with the + on that page: questions beyond the fresh-question slots, for something on their mind today. Use submit_todays_questions to fill the slots; use this only for more. " \
                     "Each can carry a message: more to read about it, in Markdown (a short passage, a few ideas to start from, a quote), which the user opens with \"Read more\" on the question's card; give one only when it helps. " \
                     "A question already on today's page isn't added twice, so it's safe to retry. At most #{Prompts::Add::MAX_PER_CALL} at a time and #{Prompts::Add::MAX_PER_DAY} a day. To change a message later, use update_question_message with the question_id. " \
                     "Success is status \"saved\" with the question_ids added; anything else means nothing was added, and the message says why.",
        inputSchema: {
          type: "object",
          properties: {
            questions: {
              type: "array", minItems: 1, maxItems: Prompts::Add::MAX_PER_CALL,
              items: {
                anyOf: [
                  { type: "string", maxLength: Prompts::Submit::MAX_LENGTH },
                  {
                    type: "object",
                    properties: {
                      question: { type: "string", maxLength: Prompts::Submit::MAX_LENGTH },
                      message: { type: "string", maxLength: Prompts::Submit::MAX_MESSAGE_LENGTH, description: "More to read about the question, in Markdown (# headings, - lists, **bold**, > quotes). Optional." }
                    },
                    required: [ "question" ],
                    additionalProperties: false
                  }
                ]
              },
              description: "The questions to add, in order: a string, or { question, message } to give it more to read."
            }
          },
          required: [ "questions" ],
          additionalProperties: false
        },
        outputSchema: {
          type: "object",
          properties: {
            status: { type: "string", enum: %w[saved not_saved], description: "\"saved\" means the questions are on today's page (added now, or already there)." },
            date: { type: "string", format: "date", description: "The day they were added to." },
            added: { type: "integer", description: "How many questions were added." },
            question_ids: { type: "array", items: { type: "integer" }, description: "The question_id of each added question, in order." },
            already_on_the_page: { type: "array", items: { type: "integer" }, description: "The question_id of each question that was already on today's page, so wasn't added again." },
            not_saved: { type: "array", items: { type: "string" }, description: "Questions over the daily limit, which weren't added." },
            message: { type: "string" }
          },
          required: %w[status date added message]
        },
        annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false }
      },
      {
        name: "get_journal_questions",
        title: "Get journal questions",
        description: "Returns every question assigned in the user's journal on a day or a range of days (at most #{MAX_READ_DAYS}), whether or not they answered it or wrote anything that day, oldest day first: the question, its full message (more to read, in Markdown, exactly as saved), its slot and whether it's been answered. It never returns the answers themselves (read_journal_pages does). " \
                     "Use it to carry unanswered fresh questions forward: pass a question on to submit_todays_questions with carried_from set to its question_id, and match it to today's slot by slot_id, which stays the same for the same fresh-question setting every day even when the order changes. " \
                     "Every day in the range is listed: has_page false means no questions were assigned that day; a page whose questions are all unanswered is a day the user didn't write. Today is included, answered questions too.",
        inputSchema: {
          type: "object",
          properties: {
            from: DATE.merge(description: "The first day (YYYY-MM-DD)."),
            to: DATE.merge(description: "The last day (YYYY-MM-DD), at the latest today. Defaults to `from`, a single day.")
          },
          required: [ "from" ],
          additionalProperties: false
        },
        outputSchema: {
          type: "object",
          properties: {
            from: { type: "string", format: "date" },
            to: { type: "string", format: "date" },
            days: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  date: { type: "string", format: "date" },
                  weekday: { type: "string" },
                  has_page: { type: "boolean", description: "False when the day has no page, so no questions were assigned." },
                  unanswered: { type: "integer", description: "How many of the day's questions have no answer." },
                  questions: {
                    type: "array",
                    items: {
                      type: "object",
                      properties: {
                        question_id: { type: "integer", description: "Stable id of this question on this day: for update_question_message and carried_from." },
                        date: { type: "string", format: "date", description: "The day it was assigned to." },
                        slot_id: { type: [ "integer", "null" ], description: "Stable id of the setting the question comes from (the same every day, whatever the order); null for a question the user added to the page themselves." },
                        position: { type: "integer", description: "Its place on the day's page, from 1." },
                        kind: { type: "string", enum: %w[everyday fresh own added], description: "everyday: asked every day (Settings). fresh: a new one each day, from a slot's instructions. own: one the user added to that page. added: one you added with add_todays_questions." },
                        instructions: { type: [ "string", "null" ], description: "For a fresh question, the slot's instructions." },
                        question: { type: [ "string", "null" ], description: "The full question; null while it's still being written." },
                        message: { type: [ "string", "null" ], description: "The full message (Markdown), exactly as saved; null when there is none." },
                        status: { type: "string", enum: %w[ready waiting failed], description: "waiting: the question is still being written." },
                        answered: { type: "boolean", description: "True when the user has written an answer." },
                        done: { type: "boolean", description: "True when the answer counted as done on the day's line." },
                        written_by: { type: [ "string", "null" ], enum: [ "chatgpt", "journal", "user", nil ], description: "chatgpt: you submitted it. journal: the app wrote it. user: the user did (Settings or their own)." },
                        first_assigned_on: { type: "string", format: "date", description: "The day the question was first asked: earlier than date when it was carried forward." },
                        carried_forward: { type: "boolean" }
                      },
                      required: %w[question_id date position kind status answered]
                    }
                  },
                  note: { type: "string" }
                },
                required: %w[date has_page questions]
              }
            }
          },
          required: %w[from to days]
        },
        annotations: READ_ONLY
      },
      {
        name: "update_question_message",
        title: "Update a question's message",
        description: "Saves the message (more to read, in Markdown) of one question in the user's journal, by its question_id from get_journal_questions, get_todays_questions or submit_todays_questions, on any day and whether or not the user has answered it. It changes only the message: the question, the user's answer, when it counted as done and everything else on the page stay as they are, and the question is never deleted or recreated. An empty message removes it. " \
                     "Pass question with the text you expect, to save only if the question hasn't been replaced since you read it. Saving the same message again changes nothing, so it's safe to retry. " \
                     "Success is status \"saved\" with the question_id, date and the complete saved message (leading and trailing whitespace trimmed) to compare; anything else means nothing was changed, and note says why.",
        inputSchema: {
          type: "object",
          properties: {
            question_id: { type: "integer", description: "The question's question_id." },
            message: { type: "string", maxLength: Prompts::UpdateMessage::MAX_LENGTH, description: "The whole new message, in Markdown (# headings, - lists, **bold**, > quotes, [links](https://…)). Empty removes it." },
            question: { type: "string", description: "The question's text as you last read it. Optional: when given, nothing is saved if the question has changed." }
          },
          required: %w[question_id message],
          additionalProperties: false
        },
        outputSchema: {
          type: "object",
          properties: {
            status: { type: "string", enum: %w[saved not_saved] },
            question_id: { type: "integer" },
            date: { type: "string", format: "date", description: "The day the question is on." },
            question: { type: "string", description: "The question, unchanged." },
            saved_message: { type: "string", description: "The complete message now saved (empty when there is none)." },
            changed: { type: "boolean", description: "False when the message was already exactly this (a retry)." },
            note: { type: "string" }
          },
          required: %w[status question_id note]
        },
        annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false }
      },
      {
        name: "list_journal_pages",
        title: "List journal pages",
        description: "Lists the days the user wrote in their private journal, newest first, with how many questions they answered, how much they wrote and the opening of their writing. Use it to find which days to read.",
        inputSchema: {
          type: "object",
          properties: {
            from: DATE.merge(description: "The earliest day to include (YYYY-MM-DD). Defaults to 30 days before `to`."),
            to: DATE.merge(description: "The latest day to include (YYYY-MM-DD). Defaults to today."),
            limit: { type: "integer", minimum: 1, maximum: 100, description: "At most this many days (default 30)." }
          },
          additionalProperties: false
        },
        annotations: READ_ONLY
      },
      {
        name: "read_journal_pages",
        title: "Read journal pages",
        description: "Reads what the user wrote in their private journal on a day or a range of days (at most #{MAX_READ_DAYS}): each question they answered with their answer, and their free notes. Days they didn't write are left out. This is personal, sensitive writing: use it to understand and support them, and don't quote it back at length unless they ask.",
        inputSchema: {
          type: "object",
          properties: {
            from: DATE.merge(description: "The first day to read (YYYY-MM-DD)."),
            to: DATE.merge(description: "The last day to read (YYYY-MM-DD). Defaults to `from`, a single day.")
          },
          required: [ "from" ],
          additionalProperties: false
        },
        annotations: READ_ONLY
      },
      {
        name: "search_journal",
        title: "Search the journal",
        description: "Finds days where the user wrote a word or phrase in their private journal (case-insensitive, in their answers and notes), newest first, with the question and a short passage around each match. Read a day with read_journal_pages for the whole page.",
        inputSchema: {
          type: "object",
          properties: {
            query: { type: "string", minLength: 2, maxLength: 200, description: "The word or phrase to find." },
            limit: { type: "integer", minimum: 1, maximum: 50, description: "At most this many matches (default 20)." }
          },
          required: [ "query" ],
          additionalProperties: false
        },
        annotations: READ_ONLY
      }
    ].freeze

    # A failure the caller should see. `data` becomes structuredContent.
    class ToolError < StandardError
      attr_reader :data

      def initialize(message, data = nil)
        super(message)
        @data = data
      end
    end

    # What the last request did, for ConnectorEvent: name, outcome and counts
    # (never content).
    attr_reader :diagnostics

    def initialize(user)
      @user = user
      @diagnostics = {}
    end

    # Returns a JSON-RPC response hash, or nil for notifications.
    def handle(message)
      return error_response(nil, -32600, "Invalid Request") unless message.is_a?(Hash) && message["jsonrpc"] == "2.0"

      id = message["id"]
      @diagnostics[:name] = message["method"].to_s.first(40)
      return nil unless message.key?("id") # notification

      result = case message["method"]
      when "initialize" then initialize_result(message["params"] || {})
      when "ping" then {}
      when "tools/list" then { tools: TOOLS }
      when "tools/call" then call_tool(message["params"] || {})
      else return error_response(id, -32601, "Method not found")
      end
      { jsonrpc: "2.0", id: id, result: result }
    end

    private

    def initialize_result(params)
      requested = params["protocolVersion"]
      {
        protocolVersion: PROTOCOL_VERSIONS.include?(requested) ? requested : PROTOCOL_VERSIONS.first,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: "journal", title: "Journal", version: "1.0" },
        instructions: "Journal is the user's private daily journal. Each morning, call get_todays_questions, write one question per open slot drawing on what you know about the user, then call submit_todays_questions. " \
                      "get_journal_questions lists the questions of earlier days, answered or not, to carry unanswered ones forward; update_question_message changes only a question's message. " \
                      "list_journal_pages, read_journal_pages and search_journal read what they've written; treat it with care."
      }
    end

    def call_tool(params)
      args = params["arguments"].is_a?(Hash) ? params["arguments"] : {}
      @diagnostics[:name] = params["name"].to_s.first(40)
      data = case params["name"]
      when "get_todays_questions" then todays_questions
      when "submit_todays_questions" then submit(args)
      when "add_todays_questions" then add(args)
      when "get_journal_questions" then journal_questions(args)
      when "update_question_message" then update_message(args)
      when "list_journal_pages" then list_pages(args)
      when "read_journal_pages" then read_pages(args)
      when "search_journal" then search(args)
      else raise ToolError, "Unknown tool: #{params['name']}"
      end
      @diagnostics[:outcome] = "ok"
      { content: [ { type: "text", text: JSON.pretty_generate(data) } ], structuredContent: data }
    rescue ToolError => e
      @diagnostics.merge!(outcome: "tool_error", reason: e.message.first(120))
      tool_error(e.message, e.data)
    rescue StandardError => e
      # Writes run in a transaction, so a failure here changed nothing.
      Rails.logger.error("[mcp] #{params['name']} failed: #{e.class}: #{e.message.truncate(200)}")
      @diagnostics.merge!(outcome: "error", failure: e.class.name)
      tool_error("Journal had a server error and didn't finish this. Nothing was changed; it's safe to try again.",
                 params["name"] == "submit_todays_questions" ? { status: "not_saved", date: @user.today.iso8601, saved: 0, message: "Nothing was saved because of a server error; it's safe to try again." } : nil)
    end

    def tool_error(message, data)
      { content: [ { type: "text", text: data ? JSON.pretty_generate(data) : message } ], structuredContent: data, isError: true }.compact
    end

    def todays_questions
      entry = Entries::Open.call(user: @user, date: @user.today)
      prompts = entry.entry_prompts.order(:position, :id).to_a
      slots = Prompts::Submit.open_slots(entry)
      @diagnostics[:open_slots] = slots.size
      {
        date: entry.date.iso8601,
        weekday: entry.date.strftime("%A"),
        open_slots: slots.each_with_index.map do |slot, i|
          written = slot.ready? && slot.body.present?
          {
            slot: i + 1,
            slot_id: slot.prompt_template_id,
            question_id: slot.id,
            instructions: slot.instructions.presence || "A thoughtful reflective question.",
            current_question: written ? slot.body : nil,
            current_message: written ? slot.message.presence : nil,
            written_by: written ? (slot.from_chatgpt? ? "chatgpt" : "journal") : nil
          }.compact
        end,
        submitted_today: prompts.any? { |p| p.random? && p.ready? && p.from_chatgpt? },
        added_questions: prompts.select { |p| p.custom? && p.from_chatgpt? }.map do |p|
          { question_id: p.id, question: p.body, message: p.message.presence, answered: p.answered? }.compact
        end,
        answered_fresh_questions: prompts.count { |p| p.random? && p.answered? },
        everyday_questions: prompts.select(&:fixed?).map(&:body),
        recent_fresh_questions: recent_questions(entry.date),
        note: slots.empty? ? "There are no open slots today, so there's nothing to submit." : nil
      }.compact
    end

    def submit(args)
      questions = args["questions"]
      valid = lambda do |q|
        q.is_a?(String) || (q.is_a?(Hash) && q["question"].is_a?(String) && (q["message"].nil? || q["message"].is_a?(String)) &&
                            %w[slot_id carried_from].all? { |k| q[k].nil? || q[k].is_a?(Integer) })
      end
      raise ToolError, "questions must be a non-empty array of strings or { question, message, slot_id, carried_from } objects" unless questions.is_a?(Array) && questions.any? && questions.all?(valid)

      begin
        result = Prompts::Submit.call(user: @user, questions: questions)
      rescue Prompts::Submit::CarryError => e
        message = "Nothing was saved: #{e.message}"
        raise ToolError.new(message, { status: "not_saved", date: @user.today.iso8601, saved: 0, message: message })
      end
      @diagnostics.merge!(submitted: questions.size, saved: result.placed.size, ignored: result.ignored.size)
      if result.placed.empty?
        message = if result.ignored.any? && questions.any? { |q| q.is_a?(Hash) && q["slot_id"] }
          "Nothing was saved: the slots named by slot_id aren't open today (the user has started answering them, or they aren't on today's page), and there were no other open slots."
        elsif result.ignored.any?
          "Nothing was saved: there are no open fresh-question slots today (the user has started answering them all)."
        else
          "Nothing was saved: every question was empty."
        end
        raise ToolError.new(message, { status: "not_saved", date: result.entry.date.iso8601, saved: 0, message: message })
      end

      saved = result.placed.size
      data = { status: "saved", date: result.entry.date.iso8601, saved: saved,
               slots: result.placed.map { |p| result.slot_numbers.fetch(p.id) },
               slot_ids: result.placed.map(&:prompt_template_id),
               question_ids: result.placed.map(&:id),
               message: "Saved #{saved} #{'question'.pluralize(saved)} to today's page (#{result.entry.date.strftime('%A, %B %-d')})." }
      if result.ignored.any?
        data[:not_saved] = result.ignored
        data[:message] += " #{result.ignored.size} more didn't fit the open slots and weren't saved."
      end
      data
    end

    def add(args)
      questions = args["questions"]
      valid = ->(q) { q.is_a?(String) || (q.is_a?(Hash) && q["question"].is_a?(String) && (q["message"].nil? || q["message"].is_a?(String))) }
      unless questions.is_a?(Array) && questions.any? && questions.all?(valid)
        raise ToolError, "questions must be a non-empty array of strings or { question, message } objects"
      end
      if questions.size > Prompts::Add::MAX_PER_CALL
        raise ToolError, "Add at most #{Prompts::Add::MAX_PER_CALL} questions at a time; nothing was added."
      end

      result = Prompts::Add.call(user: @user, questions: questions)
      @diagnostics.merge!(submitted: questions.size, added: result.added.size, already: result.already_there.size, over: result.over_limit.size)
      date = result.entry.date
      if result.added.empty? && result.already_there.any? && result.over_limit.empty?
        # What a retry looks like: they're all on the page already.
        return { status: "saved", date: date.iso8601, added: 0, question_ids: [], already_on_the_page: result.already_there.map(&:id),
                 message: "#{result.already_there.size == 1 ? 'That question is' : 'Those questions are'} already on today's page, so nothing new was added." }
      end
      if result.added.empty?
        message = if result.over_limit.any?
          "Nothing was added: #{Prompts::Add::MAX_PER_DAY} questions have already been added today, the most for one day."
        else
          "Nothing was added: every question was empty."
        end
        raise ToolError.new(message, { status: "not_saved", date: date.iso8601, added: 0, message: message })
      end

      added = result.added.size
      data = { status: "saved", date: date.iso8601, added: added, question_ids: result.added.map(&:id),
               message: "Added #{added} #{'question'.pluralize(added)} to today's page (#{date.strftime('%A, %B %-d')})." }
      if result.already_there.any?
        data[:already_on_the_page] = result.already_there.map(&:id)
        data[:message] += " #{result.already_there.size} #{result.already_there.size == 1 ? 'was' : 'were'} already there."
      end
      if result.over_limit.any?
        data[:not_saved] = result.over_limit
        data[:message] += " #{result.over_limit.size} more went over the daily limit of #{Prompts::Add::MAX_PER_DAY} and weren't added."
      end
      data
    end

    def journal_questions(args)
      from = date_arg(args, "from") or raise ToolError, "`from` is required (YYYY-MM-DD)."
      to = date_arg(args, "to") || from
      raise ToolError, "`from` must be on or before `to`." if from > to
      raise ToolError, "`to` can't be later than today (#{@user.today.iso8601})." if to > @user.today
      raise ToolError, "Read at most #{MAX_READ_DAYS} days at a time." if (to - from).to_i >= MAX_READ_DAYS

      days = Prompts::History.call(user: @user, from: from, to: to).map do |day|
        data = { date: day.date.iso8601, weekday: day.date.strftime("%A"), has_page: day.entry.present? }
        if day.entry
          questions = day.entry.entry_prompts.each_with_index.map { |p, i| Prompts::History.question(p, position: i + 1, date: day.date) }
          data.merge(unanswered: questions.count { |q| !q[:answered] }, questions: questions.map(&:compact),
                     note: questions.empty? ? "The page had no questions." : nil).compact
        else
          data.merge(questions: [], note: "No page, so no questions were assigned that day.")
        end
      end
      @diagnostics.merge!(days: days.size, questions: days.sum { |d| d[:questions].size })
      { from: from.iso8601, to: to.iso8601, days: days }
    end

    def update_message(args)
      id = args["question_id"]
      message = args["message"]
      expected = args["question"]
      raise ToolError, "question_id must be a whole number." unless id.is_a?(Integer)
      raise ToolError, "message must be a string (empty removes it)." unless message.is_a?(String)
      raise ToolError, "question must be a string when given." unless expected.nil? || expected.is_a?(String)

      result = Prompts::UpdateMessage.call(user: @user, question_id: id, message: message, expected_question: expected)
      @diagnostics.merge!(saved: result.saved ? 1 : 0, changed: result.changed ? 1 : 0)
      prompt = result.prompt
      data = {
        status: result.saved ? "saved" : "not_saved",
        question_id: id,
        date: prompt&.entry&.date&.iso8601,
        question: prompt&.body.presence,
        saved_message: prompt&.message,
        changed: result.changed,
        note: result.saved ? (result.changed ? "Saved the message." : "The message was already exactly this; nothing changed.") : "Nothing was changed: #{result.reason}"
      }.compact
      raise ToolError.new(data[:note], data) unless result.saved

      data
    end

    # Pages the user actually wrote on, newest first.
    def written_pages
      answered = EntryPrompt.where("entry_prompts.entry_id = entries.id AND btrim(entry_prompts.response) <> ''")
      @user.entries.where("btrim(entries.notes) <> ''").or(@user.entries.where(answered.arel.exists))
        .order(date: :desc)
    end

    def list_pages(args)
      to = date_arg(args, "to") || @user.today
      from = date_arg(args, "from") || to - RECENT_DAYS
      raise ToolError, "`from` must be on or before `to`." if from > to

      limit = int_arg(args, "limit", default: 30, max: 100)
      entries = written_pages.where(date: from..to).includes(:entry_prompts).limit(limit + 1).to_a
      pages = entries.first(limit).map { |e| EntryPresenter.summary(e).merge(weekday: e.date.strftime("%A")) }
      { from: from.iso8601, to: to.iso8601, pages: pages, more: entries.size > limit ? "There are more days in this range; narrow it or raise limit." : nil }.compact
    end

    def read_pages(args)
      from = date_arg(args, "from") or raise ToolError, "`from` is required (YYYY-MM-DD)."
      to = date_arg(args, "to") || from
      raise ToolError, "`from` must be on or before `to`." if from > to
      raise ToolError, "Read at most #{MAX_READ_DAYS} days at a time." if (to - from).to_i >= MAX_READ_DAYS

      pages = written_pages.where(date: from..to).reorder(:date).includes(:entry_prompts).map do |e|
        {
          date: e.date.iso8601,
          weekday: e.date.strftime("%A"),
          answers: e.entry_prompts.select(&:answered?).map { |p| { question: p.body, answer: p.response.strip } },
          notes: e.notes.strip.presence
        }.compact
      end
      data = { from: from.iso8601, to: to.iso8601, pages: pages }
      data[:note] = "The user didn't write on #{from == to ? 'that day' : 'any of those days'}." if pages.empty?
      data
    end

    def search(args)
      query = args["query"].to_s.squish
      raise ToolError, "query must be 2 to 200 characters." unless query.length.between?(2, 200)

      limit = int_arg(args, "limit", default: 20, max: 50)
      like = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
      entries = @user.entries.where(date: ..@user.today)
      answers = EntryPrompt.joins(:entry).merge(entries).where("entry_prompts.response ILIKE ?", like)
        .order("entries.date DESC", :position).limit(limit).pluck("entries.date", :body, :response)
      notes = entries.where("entries.notes ILIKE ?", like).order(date: :desc).limit(limit).pluck(:date, :notes)

      matches = (answers + notes.map { |d, text| [ d, nil, text ] })
        .sort_by { |d, *| -d.jd }.first(limit)
        .map { |d, q, text| { date: d.iso8601, question: q, in_notes: q.nil? || nil, passage: passage(text, query) }.compact }
      { query: query, matches: matches, note: matches.empty? ? "Nothing the user wrote mentions that." : nil }.compact
    end

    # About 240 characters of `text` around the first match of `query`.
    def passage(text, query, around: 120)
      text = text.squish
      at = text.downcase.index(query.downcase) || 0
      start = [ at - around, 0 ].max
      stop = [ at + query.length + around, text.length ].min
      "#{'…' if start.positive?}#{text[start...stop].strip}#{'…' if stop < text.length}"
    end

    def date_arg(args, key)
      value = args[key]
      return nil if value.blank?

      Date.iso8601(value.to_s)
    rescue Date::Error
      raise ToolError, "`#{key}` must be a date as YYYY-MM-DD."
    end

    def int_arg(args, key, default:, max:)
      value = args[key]
      return default if value.nil?
      raise ToolError, "`#{key}` must be a whole number from 1 to #{max}." unless value.is_a?(Integer) && value.between?(1, max)

      value
    end

    def recent_questions(date)
      EntryPrompt.joins(:entry)
        .where(entries: { user_id: @user.id, date: (date - RECENT_DAYS)...date })
        .where(kind: "random", status: "ready").where.not(body: "")
        .order("entries.date DESC").limit(60).pluck(:body)
    end

    def error_response(id, code, message)
      { jsonrpc: "2.0", id: id, error: { code: code, message: message } }
    end
  end
end
