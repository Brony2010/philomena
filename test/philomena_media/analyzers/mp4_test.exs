defmodule PhilomenaMedia.Analyzers.Mp4Test do
  use ExUnit.Case, async: true

  alias PhilomenaMedia.Analyzers
  alias PhilomenaMedia.Analyzers.Mp4
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Remote

  test "returns empty analysis when an MP4 has no video stream" do
    audio = Path.absname("test/support/fixtures/files/mov-silent-audio.mp4")

    assert %Result{
             animated?: false,
             dimensions: {0, 0},
             duration: duration,
             video_codec: nil
           } = Mp4.analyze(audio)

    assert duration === 0.0
  end

  test "analyzes 3GPP-branded MP4 dimensions and duration" do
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
        "-brand",
        "3gp5",
        video
      ])

    assert {:ok,
            %Result{
              animated?: true,
              dimensions: {320, 240},
              duration: duration,
              extension: "mp4",
              mime_type: "video/mp4",
              video_codec: "h264"
            }} = Analyzers.analyze_path(video)

    assert_in_delta duration, 2.0, 0.1
  end

  test "analyzes display dimensions with rotation and non-square pixels" do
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
        "5",
        "-i",
        image,
        "-t",
        "0.4",
        "-vf",
        "setsar=2/1",
        "-c:v",
        "libx264",
        "-pix_fmt",
        "yuv420p",
        video
      ])

    assert {:ok, %Result{dimensions: {640, 240}}} = Analyzers.analyze_path(video)

    narrow = Briefly.create!(extname: ".mp4")

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-i",
        video,
        "-vf",
        "setsar=9/16",
        "-c:v",
        "libx264",
        narrow
      ])

    assert {:ok, %Result{dimensions: {180, 240}}} = Analyzers.analyze_path(narrow)

    for {rotation, dimensions} <- [
          {"90", {240, 640}},
          {"-90", {240, 640}},
          {"180", {640, 240}}
        ] do
      rotated = Briefly.create!(extname: ".mp4")

      {_output, 0} =
        Remote.cmd("ffmpeg", [
          "-loglevel",
          "0",
          "-y",
          "-display_rotation",
          rotation,
          "-i",
          video,
          "-map",
          "0:v:0",
          "-c",
          "copy",
          rotated
        ])

      assert {:ok, %Result{dimensions: ^dimensions}} = Analyzers.analyze_path(rotated)
    end
  end
end
