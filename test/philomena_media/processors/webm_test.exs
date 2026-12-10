defmodule PhilomenaMedia.Processors.WebmTest do
  use ExUnit.Case, async: true

  alias PhilomenaMedia.Analyzers
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Intensities
  alias PhilomenaMedia.Processors.Webm
  alias PhilomenaMedia.Remote

  test "preserves transparency when generating a WebM preview" do
    image = Briefly.create!(extname: ".png")
    video = Briefly.create!(extname: ".webm")

    {_output, 0} =
      Remote.cmd("magick", [
        "-size",
        "32x32",
        "xc:none",
        "-fill",
        "red",
        "-draw",
        "rectangle 0,0 15,31",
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
        "-c:v",
        "libvpx",
        "-pix_fmt",
        "yuva420p",
        "-auto-alt-ref",
        "0",
        video
      ])

    {:ok, analysis} = Analyzers.analyze_path(video)
    assert {:ok, intensities} = Webm.intensities(analysis, video)
    assert intensities.nw > 10
    assert intensities.ne < 1
    edit_script = Webm.process(analysis, video, thumb: {32, 32})

    for name <- ["rendered.png", "thumb.gif"] do
      assert {:copy, preview, ^name} =
               Enum.find(edit_script[:thumbnails], &match?({:copy, _, ^name}, &1))

      assert {alphas, 0} =
               Remote.cmd("magick", [
                 preview,
                 "-coalesce",
                 "-format",
                 "%[fx:p{31,31}.a]",
                 "info:"
               ])

      assert alphas =~ ~r/\A0+\z/
    end
  end

  test "renders a non-square-pixel WebM preview and derivatives at display proportions" do
    image = Briefly.create!(extname: ".png")
    video = Briefly.create!(extname: ".webm")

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
        "libvpx",
        video
      ])

    {:ok, analysis} = Analyzers.analyze_path(video)
    assert analysis.dimensions == {320, 120}
    edit_script = Webm.process(analysis, video, thumb: {120, 120})

    assert {:ok, %{dimensions: {320, 120}}} =
             Analyzers.analyze_path(edit_script[:replace_original])

    for {name, expected} <- [
          {"full.mp4", "320x120\n"},
          {"thumb.webm", "120x44\n"},
          {"thumb.mp4", "120x44\n"},
          {"thumb.gif", "120x44\n"},
          {"rendered.png", "320x120\n"}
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
  end

  test "keeps square-pixel WebM preview dimensions" do
    image = Briefly.create!(extname: ".png")
    video = Briefly.create!(extname: ".webm")

    {_output, 0} = Remote.cmd("magick", ["-size", "160x120", "xc:red", image])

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
        "-c:v",
        "libvpx",
        video
      ])

    {:ok, analysis} = Analyzers.analyze_path(video)
    assert {:ok, %Intensities{}} = Webm.intensities(analysis, video)
    edit_script = Webm.process(analysis, video, [])

    assert {:copy, preview, "rendered.png"} =
             Enum.find(edit_script[:thumbnails], &match?({:copy, _, "rendered.png"}, &1))

    assert {"160x120", 0} = Remote.cmd("magick", ["identify", "-format", "%wx%h", preview])
  end

  test "returns an error when the preview cannot be generated" do
    invalid_video = Briefly.create!(extname: ".webm")

    assert :error = Webm.intensities(%Result{duration: 1.0, dimensions: {64, 64}}, invalid_video)
  end

  test "handles rotated WebM files with non-square pixels" do
    image = Briefly.create!(extname: ".png")
    source = Briefly.create!(extname: ".webm")
    video = Briefly.create!(extname: ".webm")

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
        "libvpx",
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
    assert analysis.dimensions == {120, 320}
    edit_script = Webm.process(analysis, video, thumb: {120, 120})

    assert {:ok, %{dimensions: {120, 320}}} =
             Analyzers.analyze_path(edit_script[:replace_original])

    for {name, expected} <- [
          {"full.mp4", "120x320\n"},
          {"thumb.webm", "44x120\n"},
          {"thumb.mp4", "44x120\n"},
          {"thumb.gif", "44x120\n"},
          {"rendered.png", "120x320\n"}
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

    for name <- ["rendered.png", "full.mp4"] do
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
                 "%[fx:p{60,10}.r > p{60,10}.b] %[fx:p{60,310}.b > p{60,310}.r]",
                 "info:"
               ])
    end
  end
end
