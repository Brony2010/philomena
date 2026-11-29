defmodule PhilomenaMedia.Processors.Mp4 do
  @moduledoc false

  alias PhilomenaMedia.Intensities
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Remote
  alias PhilomenaMedia.GifPreview
  alias PhilomenaMedia.Processors.Processor
  alias PhilomenaMedia.Processors
  import Bitwise

  @behaviour Processor

  @spec versions(Processors.version_list()) :: [Processors.version_filename()]
  def versions(sizes) do
    webm_versions = Enum.map(sizes, fn {name, _} -> "#{name}.webm" end)
    mp4_versions = Enum.map(sizes, fn {name, _} -> "#{name}.mp4" end)

    gif_versions =
      sizes
      |> Enum.filter(fn {name, _} -> name in [:thumb_tiny, :thumb_small, :thumb] end)
      |> Enum.map(fn {name, _} -> "#{name}.gif" end)

    ["full.webm", "rendered.png"] ++ webm_versions ++ mp4_versions ++ gif_versions
  end

  @spec process(Result.t(), Path.t(), Processors.version_list()) :: Processors.edit_script()
  def process(analysis, file, versions) do
    dimensions = analysis.dimensions
    duration = analysis.duration
    stripped = strip(file)
    {:ok, preview} = preview(duration, stripped)

    webm =
      try do
        scale_webm_only(stripped, dimensions, dimensions)
      rescue
        MatchError ->
          transcoded = transcode_audio_to_aac(stripped)
          scale_webm_only(transcoded, dimensions, dimensions)
      end

    {:ok, intensities} = Intensities.file(preview)

    scaled =
      Enum.flat_map(versions, fn scale_tuple ->
        try do
          scale(stripped, duration, dimensions, scale_tuple)
        rescue
          MatchError ->
            transcoded = transcode_audio_to_aac(stripped)
            scale(transcoded, duration, dimensions, scale_tuple)
        end
      end)

    webm = [{:copy, webm, "full.webm"}]

    [
      replace_original: stripped,
      intensities: intensities,
      thumbnails: scaled ++ webm ++ [{:copy, preview, "rendered.png"}]
    ]
  end

  @spec post_process(Result.t(), Path.t()) :: Processors.edit_script()
  def post_process(_analysis, _file), do: []

  @spec intensities(Result.t(), Path.t()) :: {:ok, Intensities.t()} | :error
  def intensities(analysis, file) do
    with {:ok, preview} <- preview(analysis.duration, file) do
      Intensities.file(preview)
    end
  end

  defp preview(duration, file) do
    preview = Briefly.create!(extname: ".png")

    case Remote.cmd("ffmpeg", [
           "-loglevel",
           "0",
           "-y",
           "-ss",
           to_string(duration / 2),
           "-i",
           file,
           "-map",
           "0:v:0",
           "-frames:v",
           "1",
           preview
         ]) do
      {_output, 0} ->
        {:ok, preview}

      _ ->
        :error
    end
  end

  defp strip(file) do
    stripped = Briefly.create!(extname: ".mp4")

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-i",
        file,
        "-map_metadata",
        "-1",
        "-map_chapters",
        "-1",
        "-c",
        "copy",
        "-map",
        "0:v:0",
        "-map",
        "0:a:0?",
        "-movflags",
        "+faststart",
        stripped
      ])

    stripped
  end

  defp transcode_audio_to_aac(file) do
    transcoded = Briefly.create!(extname: ".mp4")

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-i",
        file,
        "-map",
        "0:v:0",
        "-map",
        "0:a:0?",
        "-c:v",
        "copy",
        "-c:a",
        "aac",
        "-movflags",
        "+faststart",
        transcoded
      ])

    transcoded
  end

  defp scale(file, duration, dimensions, {thumb_name, target_dimensions}) do
    {webm, mp4} = scale_videos(file, dimensions, target_dimensions)

    if thumb_name in [:thumb, :thumb_small, :thumb_tiny] do
      gif = scale_gif(file, duration, dimensions, target_dimensions)

      [
        {:copy, webm, "#{thumb_name}.webm"},
        {:copy, mp4, "#{thumb_name}.mp4"},
        {:copy, gif, "#{thumb_name}.gif"}
      ]
    else
      [
        {:copy, webm, "#{thumb_name}.webm"},
        {:copy, mp4, "#{thumb_name}.mp4"}
      ]
    end
  end

  defp scale_videos(file, dimensions, target_dimensions) do
    filter = scale_filter(dimensions, target_dimensions)
    webm = Briefly.create!(extname: ".webm")
    mp4 = Briefly.create!(extname: ".mp4")

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-i",
        file,
        "-map",
        "0:v:0",
        "-map",
        "0:a:0?",
        "-c:v",
        "libvpx",
        "-c:a",
        "libopus",
        "-deadline",
        "good",
        "-cpu-used",
        "5",
        "-auto-alt-ref",
        "0",
        "-qmin",
        "15",
        "-qmax",
        "35",
        "-crf",
        "31",
        "-vf",
        filter,
        "-threads",
        "4",
        "-max_muxing_queue_size",
        "4096",
        "-slices",
        "8",
        webm,
        "-map",
        "0:v:0",
        "-map",
        "0:a:0?",
        "-c:v",
        "libx264",
        "-c:a",
        "aac",
        "-pix_fmt",
        "yuv420p",
        "-profile:v",
        "main",
        "-preset",
        "medium",
        "-crf",
        "18",
        "-vf",
        filter,
        "-threads",
        "4",
        "-max_muxing_queue_size",
        "4096",
        "-movflags",
        "+faststart",
        mp4
      ])

    {webm, mp4}
  end

  defp scale_webm_only(file, dimensions, target_dimensions) do
    filter = scale_filter(dimensions, target_dimensions)
    webm = Briefly.create!(extname: ".webm")

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-i",
        file,
        "-map",
        "0:v:0",
        "-map",
        "0:a:0?",
        "-c:v",
        "libvpx",
        "-c:a",
        "libopus",
        "-deadline",
        "good",
        "-cpu-used",
        "5",
        "-auto-alt-ref",
        "0",
        "-qmin",
        "15",
        "-qmax",
        "35",
        "-crf",
        "31",
        "-vf",
        filter,
        "-threads",
        "4",
        "-max_muxing_queue_size",
        "4096",
        "-slices",
        "8",
        webm
      ])

    webm
  end

  defp scale_gif(file, duration, dimensions, target_dimensions) do
    {width, height} = box_dimensions(dimensions, target_dimensions)
    gif = Briefly.create!(extname: ".gif")

    GifPreview.preview(file, gif, duration, {width, height})

    gif
  end

  defp scale_filter(dimensions, target_dimensions) do
    {width, height} = box_dimensions(dimensions, target_dimensions)
    "scale=w=#{width}:h=#{height},setsar=1"
  end

  # x264 requires image dimensions to be a multiple of 2
  # -2 = ~1
  defp box_dimensions({width, height}, {target_width, target_height}) do
    ratio = min(target_width / width, target_height / height)
    new_width = min(max(trunc(width * ratio) &&& -2, 2), target_width)
    new_height = min(max(trunc(height * ratio) &&& -2, 2), target_height)

    {new_width, new_height}
  end
end
