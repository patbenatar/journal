module Mcp
  # The Journal MCP server (JSON-RPC over streamable HTTP, JSON responses), for
  # the user's ChatGPT. It writes their fresh questions using what ChatGPT
  # remembers about them; it never exposes what they've written.
  #
  #   get_todays_questions    (read)  today's open fresh-question slots, with
  #                                   their instructions, and recent questions
  #   submit_todays_questions (write) fills those slots (Prompts::Submit)
  class Server
    PROTOCOL_VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26].freeze
    RECENT_DAYS = 30

    TOOLS = [
      {
        name: "get_todays_questions",
        title: "Get today's journal questions",
        description: "Returns today's open fresh-question slots in the user's private journal, each with the user's instructions for what that question should explore, plus the questions they already get every day and the fresh questions from recent days (don't repeat those). Call this before submit_todays_questions.",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
        annotations: { readOnlyHint: true, openWorldHint: false }
      },
      {
        name: "submit_todays_questions",
        title: "Submit today's journal questions",
        description: "Writes today's fresh journaling questions into the user's journal: one question per open slot from get_todays_questions, in the same order. Write each as a single warm, specific question or invitation (at most two sentences, second person), following that slot's instructions and grounded in what you know about the user's life right now, without quoting it back or sounding clinical. Submitting again replaces questions the user hasn't started answering.",
        inputSchema: {
          type: "object",
          properties: {
            questions: {
              type: "array", minItems: 1, maxItems: 10,
              items: { type: "string", maxLength: Prompts::Submit::MAX_LENGTH },
              description: "One question per open slot, in slot order."
            }
          },
          required: [ "questions" ],
          additionalProperties: false
        },
        annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false }
      }
    ].freeze

    class ToolError < StandardError; end

    def initialize(user)
      @user = user
    end

    # Returns a JSON-RPC response hash, or nil for notifications.
    def handle(message)
      return error_response(nil, -32600, "Invalid Request") unless message.is_a?(Hash) && message["jsonrpc"] == "2.0"

      id = message["id"]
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
        instructions: "Journal is the user's private daily journal. Each morning, call get_todays_questions, write one question per open slot drawing on what you know about the user, then call submit_todays_questions."
      }
    end

    def call_tool(params)
      args = params["arguments"].is_a?(Hash) ? params["arguments"] : {}
      data = case params["name"]
      when "get_todays_questions" then todays_questions
      when "submit_todays_questions" then submit(args)
      else raise ToolError, "Unknown tool: #{params['name']}"
      end
      Rails.logger.info("[mcp] user=#{@user.id} tool=#{params['name']}")
      { content: [ { type: "text", text: JSON.pretty_generate(data) } ], structuredContent: data }
    rescue ToolError => e
      { content: [ { type: "text", text: e.message } ], isError: true }
    end

    def todays_questions
      entry = Entries::Open.call(user: @user, date: @user.today)
      prompts = entry.entry_prompts.order(:position, :id).to_a
      slots = Prompts::Submit.open_slots(entry)
      {
        date: entry.date.iso8601,
        weekday: entry.date.strftime("%A"),
        open_slots: slots.each_with_index.map do |slot, i|
          {
            slot: i + 1,
            instructions: slot.instructions.presence || "A thoughtful reflective question.",
            current_question: slot.ready? && slot.body.present? ? slot.body : nil
          }.compact
        end,
        answered_fresh_questions: prompts.count { |p| p.random? && p.answered? },
        everyday_questions: prompts.select(&:fixed?).map(&:body),
        recent_fresh_questions: recent_questions(entry.date),
        note: slots.empty? ? "There are no open slots today, so there's nothing to submit." : nil
      }.compact
    end

    def submit(args)
      questions = args["questions"]
      raise ToolError, "questions must be a non-empty array of strings" unless questions.is_a?(Array) && questions.any? && questions.all?(String)

      result = Prompts::Submit.call(user: @user, questions: questions)
      raise ToolError, "There are no open fresh-question slots today; nothing was saved." if result.placed.empty? && result.ignored.any?

      saved = result.placed.size
      data = { date: result.entry.date.iso8601, saved: saved,
               message: "Saved #{saved} #{'question'.pluralize(saved)} to today's page." }
      if result.ignored.any?
        data[:not_saved] = result.ignored
        data[:message] += " #{result.ignored.size} more didn't fit the open slots and weren't saved."
      end
      data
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
