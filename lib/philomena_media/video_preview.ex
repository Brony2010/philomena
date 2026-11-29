defmodule PhilomenaMedia.VideoPreview do
  @moduledoc false

  alias PhilomenaMedia.Remote

  @spec preview(Path.t(), float(), {pos_integer(), pos_integer()}) :: {:ok, Path.t()} | :error
  def preview(file, duration, {width, height}) do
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
           "-vf",
           "scale=w=#{width}:h=#{height},setsar=1",
           preview
         ]) do
      {_output, 0} ->
        {:ok, preview}

      _ ->
        :error
    end
  end
end
