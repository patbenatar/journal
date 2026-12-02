# Puma configuration. See https://puma.io/puma/Puma/DSL.html.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count

port ENV.fetch("PORT", 3000)

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart

# Run the Solid Queue supervisor inside Puma (no separate worker pod).
plugin :solid_queue if ENV["SOLID_QUEUE_IN_PUMA"]

# Same memory trade-off as MealMate: `async` runs Solid Queue's dispatcher,
# worker and scheduler as threads inside the one Puma process instead of
# forking three more Ruby VMs. Our jobs are I/O-bound (OpenAI calls), so they
# share the GVL happily. Set SOLID_QUEUE_MODE=fork to revert without a deploy.
solid_queue_async = ENV["SOLID_QUEUE_IN_PUMA"] && ENV.fetch("SOLID_QUEUE_MODE", "async") == "async"
solid_queue_mode :async if solid_queue_async

if solid_queue_async
  workers 0
else
  workers ENV.fetch("WEB_CONCURRENCY", 0).to_i
end

pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
