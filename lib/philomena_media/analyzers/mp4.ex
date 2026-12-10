defmodule PhilomenaMedia.Analyzers.Mp4 do
  @moduledoc false

  alias PhilomenaMedia.Analyzers.Analyzer
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Analyzers.Video
  alias PhilomenaMedia.Remote

  @behaviour Analyzer

  @spec analyze(Path.t()) :: Result.t()
  def analyze(file) do
    stats = stats(file)

    %Result{
      extension: "mp4",
      mime_type: "video/mp4",
      video_codec: stats.video_codec,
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
           "-show_entries",
           "stream=codec_name,width,height,sample_aspect_ratio:stream_tags=rotate:stream_side_data=rotation:format=duration",
           "-of",
           "json",
           "-i",
           file
         ]) do
      {output, 0} ->
        case JSON.decode!(output) do
          %{"streams" => [stream], "format" => %{"duration" => duration}} ->
            %{"width" => width, "height" => height} = stream
            {duration, ""} = Float.parse(duration)
            width = display_width(width, stream["sample_aspect_ratio"])

            %{
              animated?: true,
              dimensions: Video.dimensions({width, height}, stream),
              duration: duration,
              video_codec: stream["codec_name"]
            }

          _ ->
            empty_stats()
        end

      _ ->
        empty_stats()
    end
  end

  defp empty_stats do
    %{animated?: false, dimensions: {0, 0}, duration: 0.0, video_codec: nil}
  end

  defp display_width(width, ratio) when ratio in [nil, "N/A", "0:1"], do: width

  defp display_width(width, ratio) do
    [num, den] = ratio |> String.split(":") |> Enum.map(&String.to_integer/1)
    true = num > 0 and den > 0
    max(round(width * num / den), 1)
  end
end
