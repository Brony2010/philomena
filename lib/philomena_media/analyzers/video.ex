defmodule PhilomenaMedia.Analyzers.Video do
  @moduledoc false

  @spec dimensions({integer(), integer()}, map()) :: {integer(), integer()}
  def dimensions({width, height}, stream) do
    rotation =
      Enum.find_value(stream["side_data_list"] || [], fn side_data ->
        side_data["rotation"]
      end) || String.to_integer(get_in(stream, ["tags", "rotate"]) || "0")

    if Integer.mod(rotation, 180) == 90, do: {height, width}, else: {width, height}
  end
end
