defmodule PhilomenaMedia.VideoPreview do
  @moduledoc false

  alias PhilomenaMedia.Remote

  @spec preview(Path.t(), float(), {pos_integer(), pos_integer()}) :: {:ok, Path.t()} | :error
  @spec preview(Path.t(), float(), {pos_integer(), pos_integer()}, String.t() | nil) ::
          {:ok, Path.t()} | :error
  def preview(file, duration, {width, height}, decoder \\ nil) do
    preview = Briefly.create!(extname: ".png")

    decoder_options = if decoder, do: ["-c:v", decoder], else: []

    case Remote.cmd(
           "ffmpeg",
           [
             "-loglevel",
             "0",
             "-y",
             "-ss",
             to_string(duration / 2)
           ] ++
             decoder_options ++
             [
               "-i",
               file,
               "-map",
               "0:v:0",
               "-frames:v",
               "1",
               "-vf",
               "scale=w=#{width}:h=#{height},setsar=1",
               preview
             ]
         ) do
      {_output, 0} ->
        {:ok, preview}

      _ ->
        :error
    end
  end
end
