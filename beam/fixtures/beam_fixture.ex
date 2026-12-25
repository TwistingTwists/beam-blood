# Compiled by `check.sh`, never run. See `beam_fixture.erl`.
defmodule BeamFixture do
  @moduledoc "A module with documentation, a struct, a macro and a guard."

  defstruct name: "none", size: 0, tags: []

  defguard is_big(n) when is_integer(n) and n > 1_000_000_000_000_000_000_000

  defmacro twice(x), do: quote(do: unquote(x) + unquote(x))

  @doc "Comprehensions, pipes and interpolation."
  def words(text) do
    for word <- String.split(text), byte_size(word) > 2, into: %{} do
      {word, "#{String.upcase(word)}é"}
    end
  end

  def update(%__MODULE__{size: size} = s, by) when is_big(by), do: %{s | size: size + by, tags: [:big | s.tags]}
  def update(%__MODULE__{} = s, by), do: Map.update!(s, :size, &(&1 + by))

  def with_all(a) do
    with {:ok, x} <- a, <<n::16, rest::binary>> <- x do
      {n, rest}
    else
      other -> raise ArgumentError, "got #{inspect(other)}"
    end
  end
end

defprotocol BeamFixture.Size do
  def size(x)
end

defimpl BeamFixture.Size, for: List do
  def size(x), do: length(x)
end

defimpl BeamFixture.Size, for: BeamFixture do
  def size(%{size: n}), do: n
end
