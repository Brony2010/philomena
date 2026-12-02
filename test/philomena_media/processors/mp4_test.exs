defmodule PhilomenaMedia.Processors.Mp4Test do
  use ExUnit.Case, async: true

  alias PhilomenaMedia.Analyzers
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Intensities
  alias PhilomenaMedia.Processors.Mp4
  alias PhilomenaMedia.Remote

  test "processes the primary streams of a multi-stream MP4 upload" do
    image = Briefly.create!(extname: ".png")
    secondary_image = Briefly.create!(extname: ".png")
    video = Briefly.create!(extname: ".mp4")

    {_output, 0} = Remote.cmd("magick", ["-size", "320x240", "xc:red", image])
    {_output, 0} = Remote.cmd("magick", ["-size", "64x64", "xc:blue", secondary_image])

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "error",
        "-y",
        "-loop",
        "1",
        "-framerate",
        "10",
        "-i",
        image,
        "-loop",
        "1",
        "-framerate",
        "10",
        "-i",
        secondary_image,
        "-t",
        "2",
        "-map",
        "0:v:0",
        "-map",
        "1:v:0",
        "-c:v",
        "libx264",
        "-pix_fmt",
        "yuv420p",
        video
      ])

    {:ok, analysis} = Analyzers.analyze_path(video)
    assert analysis.dimensions == {320, 240}
    assert {:ok, %Intensities{}} = Mp4.intensities(analysis, video)
    edit_script = Mp4.process(analysis, video, thumb: {320, 240})

    thumbnails = edit_script[:thumbnails]

    assert {:copy, full_webm, "full.webm"} =
             Enum.find(thumbnails, &match?({:copy, _, "full.webm"}, &1))

    assert {:copy, thumb_mp4, "thumb.mp4"} =
             Enum.find(thumbnails, &match?({:copy, _, "thumb.mp4"}, &1))

    assert {:copy, preview, "rendered.png"} =
             Enum.find(thumbnails, &match?({:copy, _, "rendered.png"}, &1))

    assert {"PNG", 0} = Remote.cmd("magick", ["identify", "-format", "%m", preview])

    assert {"h264,yuv420p\n", 0} =
             Remote.cmd("ffprobe", [
               "-v",
               "error",
               "-select_streams",
               "v:0",
               "-show_entries",
               "stream=codec_name,pix_fmt",
               "-of",
               "csv=p=0",
               thumb_mp4
             ])

    for output <- [full_webm, thumb_mp4] do
      {stream_types, 0} =
        Remote.cmd("ffprobe", [
          "-v",
          "error",
          "-show_entries",
          "stream=codec_type",
          "-of",
          "default=noprint_wrappers=1:nokey=1",
          output
        ])

      assert stream_types |> String.trim() |> String.split("\n") == ["video"]
    end
  end

  test "returns an error when the preview cannot be generated" do
    invalid_video = Briefly.create!(extname: ".mp4")

    assert :error = Mp4.intensities(%Result{duration: 1.0, dimensions: {64, 64}}, invalid_video)
  end

  test "transcodes the full-size HEVC MP4 to H.264" do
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
        "libx265",
        "-pix_fmt",
        "yuv420p",
        "-tag:v",
        "hvc1",
        video
      ])

    assert {:ok, %{video_codec: "hevc"} = analysis} = Analyzers.analyze_path(video)
    edit_script = Mp4.process(analysis, video, [])

    assert {:ok, %{video_codec: "h264"}} =
             Analyzers.analyze_path(edit_script[:replace_original])

    assert {:copy, full_webm, "full.webm"} =
             Enum.find(edit_script[:thumbnails], &match?({:copy, _, "full.webm"}, &1))

    assert {:ok, %{video_codec: "hevc"}} = Analyzers.analyze_path(video)
    assert File.exists?(full_webm)
  end

  test "renders rotated non-square pixels with the correct orientation and proportions" do
    image = Briefly.create!(extname: ".png")
    source = Briefly.create!(extname: ".mp4")
    video = Briefly.create!(extname: ".mp4")

    {_output, 0} =
      Remote.cmd("magick", [
        "-size",
        "320x240",
        "xc:red",
        "-fill",
        "blue",
        "-draw",
        "rectangle 0,0 159,239",
        image
      ])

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
        source
      ])

    {_output, 0} =
      Remote.cmd("ffmpeg", [
        "-loglevel",
        "0",
        "-y",
        "-display_rotation",
        "90",
        "-i",
        source,
        "-map",
        "0:v:0",
        "-c",
        "copy",
        video
      ])

    {:ok, analysis} = Analyzers.analyze_path(video)
    assert analysis.dimensions == {240, 640}
    edit_script = Mp4.process(analysis, video, thumb: {120, 120})

    assert {:ok, %{dimensions: {240, 640}}} =
             Analyzers.analyze_path(edit_script[:replace_original])

    for {name, expected} <- [
          {"full.webm", "240x640\n"},
          {"thumb.webm", "44x120\n"},
          {"thumb.mp4", "44x120\n"},
          {"thumb.gif", "44x120\n"},
          {"rendered.png", "240x640\n"}
        ] do
      assert {:copy, output, ^name} =
               Enum.find(edit_script[:thumbnails], &match?({:copy, _, ^name}, &1))

      assert {^expected, 0} =
               Remote.cmd("ffprobe", [
                 "-v",
                 "error",
                 "-select_streams",
                 "v:0",
                 "-show_entries",
                 "stream=width,height",
                 "-of",
                 "csv=p=0:s=x",
                 output
               ])
    end

    for name <- ["rendered.png", "full.webm"] do
      {:copy, output, ^name} =
        Enum.find(edit_script[:thumbnails], &match?({:copy, _, ^name}, &1))

      frame = Briefly.create!(extname: ".png")

      {_output, 0} =
        Remote.cmd("ffmpeg", [
          "-loglevel",
          "0",
          "-y",
          "-i",
          output,
          "-frames:v",
          "1",
          frame
        ])

      assert {"1 1", 0} =
               Remote.cmd("magick", [
                 frame,
                 "-format",
                 "%[fx:p{120,10}.r > p{120,10}.b] %[fx:p{120,630}.b > p{120,630}.r]",
                 "info:"
               ])
    end
  end
end
