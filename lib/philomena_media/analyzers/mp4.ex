defmodule PhilomenaMedia.Analyzers.Mp4 do
  @moduledoc false

  alias PhilomenaMedia.Analyzers.Analyzer
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Remote

  @behaviour Analyzer

  @spec analyze(Path.t()) :: Result.t()
  def analyze(file) do
    stats = stats(file)

    %Result{
      extension: "mp4",
      mime_type: "video/mp4",
      animated?: stats.animated?,
      duration: stats.duration,
      dimensions: stats.dimensions
    }
  end

  defp stats(file) do
    case Remote.cmd("ffprobe", [
           "-v",
           "error",
           "-select_streams",
           "v:0",
           "-count_frames",
           "-show_entries",
           "stream=width,height,nb_read_frames:format=duration",
           "-of",
           "default=noprint_wrappers=1",
           "-i",
           file
         ]) do
      {output, 0} ->
        stats =
          output
          |> String.trim()
          |> String.split("\n")
          |> Map.new(fn line ->
            [key, value] = String.split(line, "=", parts: 2)
            {key, value}
          end)

        frames = String.to_integer(stats["nb_read_frames"])
        width = String.to_integer(stats["width"])
        height = String.to_integer(stats["height"])
        {duration, ""} = Float.parse(stats["duration"])

        %{
          animated?: frames > 1,
          dimensions: {width, height},
          duration: duration
        }

      _ ->
        %{
          animated?: false,
          dimensions: {0, 0},
          duration: 0.0
        }
    end
  end
end
