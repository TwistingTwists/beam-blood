defmodule :sim_jobs do
  @moduledoc "One recurring job per virtual day for thirty days."
  @day 86_400_000

  def month, do: run(1, @day)
  def smoke, do: run(1, 1)

  defp run(31, _interval), do: 0

  defp run(day, interval) do
    ref = :erlang.start_timer(interval, self(), day)
    receive do
      {:timeout, ^ref, ^day} -> run(day + 1, interval)
    end
  end
end
