defmodule Philomena.Images.Mov do
  @moduledoc false

  alias Philomena.Images.Image
  alias PhilomenaMedia.Remote
  alias PhilomenaMedia.Sha512
  alias PhilomenaMedia.Upload
  alias PhilomenaMedia.Uploader

  require Logger

  def analyze_upload(image, %Upload{} = upload) do
    size = File.stat!(upload.path).size

    changeset =
      image
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.put_change(:image_size, size)
      |> Image.validate_image_size()

    if changeset.valid? do
      convert_mov(image, upload, size)
    else
      changeset
    end
  end

  defp convert_mov(image, %Upload{} = upload, size) do
    output = Plug.Upload.random_file!("mov-conversion")

    case convert_to_mp4(upload.path, output) do
      {_, 0} ->
        converted = %Upload{upload | path: output}

        image
        |> Uploader.analyze_upload("image", converted, &Image.image_changeset/2)
        |> Ecto.Changeset.put_change(:image_orig_size, size)
        |> Ecto.Changeset.put_change(:image_orig_sha512_hash, Sha512.file(upload.path))

      {_, status} ->
        Logger.warning("MOV conversion failed with ffmpeg status #{status}")

        conversion_error(image)

      :probe_error ->
        conversion_error(image)
    end
  end

  defp conversion_error(image) do
    image
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.add_error(:image, "could not be converted to MP4")
  end

  defp convert_to_mp4(input, output) do
    case remuxable?(input) do
      {:ok, true} ->
        case run_ffmpeg(input, output, ["-c", "copy"]) do
          {_, 0} = result ->
            result

          {_, status} ->
            Logger.warning(
              "MOV remux failed with ffmpeg status #{status}; retrying with encoding"
            )

            run_ffmpeg(input, output, encoding_options())
        end

      {:ok, false} ->
        run_ffmpeg(input, output, encoding_options())

      :error ->
        :probe_error
    end
  end

  defp remuxable?(input) do
    case Remote.cmd("ffprobe", [
           "-v",
           "error",
           "-protocol_whitelist",
           "file",
           "-show_entries",
           "stream=codec_type,codec_name,profile,pix_fmt,level,width,height,field_order,color_transfer,color_primaries,color_space,channels,sample_rate:stream_disposition=attached_pic",
           "-of",
           "json",
           "-i",
           input
         ]) do
      {output, 0} ->
        case JSON.decode(output) do
          {:ok, %{"streams" => streams}} when is_list(streams) ->
            video = Enum.find(streams, &match?(%{"codec_type" => "video"}, &1))
            audio = Enum.find(streams, &match?(%{"codec_type" => "audio"}, &1))
            {:ok, compatible_video?(video) and compatible_audio?(audio)}

          _ ->
            Logger.warning("MOV probe returned invalid stream information")
            :error
        end

      {_, status} ->
        Logger.warning("MOV probe failed with ffprobe status #{status}")
        :error
    end
  end

  # Only copy common browser-compatible streams; unknown or unsupported formats are encoded.
  defp compatible_video?(
         %{
           "codec_name" => "h264",
           "profile" => profile,
           "pix_fmt" => "yuv420p",
           "level" => level,
           "width" => width,
           "height" => height,
           "field_order" => "progressive",
           "disposition" => %{"attached_pic" => 0}
         } = stream
       )
       when profile in ["Constrained Baseline", "Baseline", "Main", "High"] and
              is_integer(level) and level in 10..41 and is_integer(width) and width > 0 and
              rem(width, 2) == 0 and is_integer(height) and height > 0 and rem(height, 2) == 0 do
    stream["color_transfer"] not in ["smpte2084", "arib-std-b67"] and
      stream["color_primaries"] != "bt2020" and
      stream["color_space"] not in ["bt2020nc", "bt2020c"]
  end

  defp compatible_video?(_stream), do: false

  defp compatible_audio?(nil), do: true

  defp compatible_audio?(%{
         "codec_name" => "aac",
         "profile" => "LC",
         "channels" => channels,
         "sample_rate" => rate
       })
       when channels in [1, 2] and rate in ["44100", "48000"],
       do: true

  defp compatible_audio?(_stream), do: false

  defp run_ffmpeg(input, output, options) do
    args = [
      "-loglevel",
      "error",
      "-xerror",
      "-y",
      "-protocol_whitelist",
      "file",
      # Keep rotation metadata so display dimensions and pixel aspect ratio remain correct.
      "-noautorotate",
      "-i",
      input,
      "-map",
      "0:v:0",
      "-map",
      "0:a:0?",
      "-map_metadata",
      "-1",
      "-map_chapters",
      "-1"
    ]

    Remote.cmd("ffmpeg", args ++ options ++ ["-movflags", "+faststart", "-f", "mp4", output])
  end

  defp encoding_options do
    [
      "-c:v",
      "libx264",
      "-preset",
      "medium",
      "-crf",
      "18",
      "-pix_fmt",
      "yuv420p",
      "-profile:v",
      "main",
      "-threads",
      "4",
      "-vf",
      "scale=trunc(iw/2)*2:trunc(ih/2)*2",
      "-c:a",
      "aac"
    ]
  end
end
