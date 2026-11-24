defmodule PhilomenaMedia.Processors.Mp4Test do
  use ExUnit.Case, async: true

  alias PhilomenaMedia.Analyzers
  alias PhilomenaMedia.Processors.Mp4
  alias PhilomenaMedia.Remote

  test "generates a preview for an MP4 upload" do
    image = Briefly.create!(extname: ".png")
    video = Briefly.create!(extname: ".mp4")

    {_output, 0} = Remote.cmd("magick", ["-size", "320x240", "xc:red", image])

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-loop",
        "1",
        "-framerate",
        "10",
        "-i",
        image,
        "-t",
        "2",
        "-c:v",
        "libx264",
        "-pix_fmt",
        "yuv420p",
        video
      ])

    {:ok, analysis} = Analyzers.analyze_path(video)
    edit_script = Mp4.process(analysis, video, [])

    assert [{:copy, _webm, "full.webm"}, {:copy, preview, "rendered.png"}] =
             edit_script[:thumbnails]

    assert {"PNG", 0} = Remote.cmd("magick", ["identify", "-format", "%m", preview])
  end
end
