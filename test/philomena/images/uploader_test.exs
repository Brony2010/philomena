defmodule Philomena.Images.UploaderTest do
  use ExUnit.Case, async: false
  use Patch

  alias Philomena.Images.Image
  alias Philomena.Images.Uploader
  alias PhilomenaMedia.Analyzers
  alias PhilomenaMedia.Processors.Mp4
  alias PhilomenaMedia.Remote
  alias PhilomenaMedia.Sha512
  alias PhilomenaMedia.Upload

  for codec <- ["libx264", "libx265"] do
    test "converts a #{codec} MOV into an MP4 for the existing processor" do
      upload = mov_upload(unquote(codec))
      original_hash = Sha512.file(upload.path)
      original_size = File.stat!(upload.path).size

      changeset = Uploader.analyze_upload(%Image{}, upload)
      assert changeset.valid?
      image = Ecto.Changeset.apply_changes(changeset)

      assert image.image_format == "mp4"
      assert image.image_mime_type == "video/mp4"
      assert image.image_name == "camera.mov"
      assert image.image_orig_size == original_size
      assert image.image_orig_sha512_hash == original_hash
      assert image.image_sha512_hash == Sha512.file(image.uploaded_image)
      assert {:ok, analysis} = Analyzers.analyze_path(image.uploaded_image)
      assert analysis.video_codec == "h264"
      assert analysis.dimensions == {320, 240}

      script = Mp4.process(analysis, image.uploaded_image, thumb: {160, 120})

      assert {:copy, _, "full.webm"} =
               Enum.find(script[:thumbnails], &match?({:copy, _, "full.webm"}, &1))

      assert {:copy, _, "thumb.mp4"} =
               Enum.find(script[:thumbnails], &match?({:copy, _, "thumb.mp4"}, &1))
    end
  end

  test "remuxes compatible H.264 and AAC streams without changing their packets" do
    upload = mov_upload("libx264")
    audio = Path.absname("test/support/fixtures/files/mov-silent-audio.mp4")
    with_audio = Briefly.create!(extname: ".mov")

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
               "-y",
               "-i",
               upload.path,
               "-i",
               audio,
               "-map",
               "0:v:0",
               "-map",
               "1:a:0",
               "-c:v",
               "copy",
               "-c:a",
               "aac",
               "-ar",
               "48000",
               "-f",
               "mov",
               with_audio
             ])

    changeset = Uploader.analyze_upload(%Image{}, %Upload{upload | path: with_audio})
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)

    for stream <- ["v:0", "a:0"] do
      assert packet_hashes(with_audio, stream) == packet_hashes(image.uploaded_image, stream)
    end

    {:ok, analysis} = Analyzers.analyze_path(image.uploaded_image)
    script = Mp4.process(analysis, image.uploaded_image, [])
    assert packet_hashes(with_audio, "v:0") == packet_hashes(script[:replace_original], "v:0")
    assert packet_hashes(with_audio, "a:0") == packet_hashes(script[:replace_original], "a:0")
  end

  test "remuxes compatible H.264 without audio" do
    upload = mov_upload("libx264")
    changeset = Uploader.analyze_upload(%Image{}, upload)
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)

    assert packet_hashes(upload.path, "v:0") == packet_hashes(image.uploaded_image, "v:0")
  end

  test "re-encodes H.264 with an incompatible pixel format" do
    upload = mov_upload("libx264")
    incompatible = Briefly.create!(extname: ".mov")

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
               "-y",
               "-i",
               upload.path,
               "-c:v",
               "libx264",
               "-pix_fmt",
               "yuv444p",
               "-f",
               "mov",
               incompatible
             ])

    changeset = Uploader.analyze_upload(%Image{}, %Upload{upload | path: incompatible})
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)

    assert packet_hashes(incompatible, "v:0") != packet_hashes(image.uploaded_image, "v:0")

    assert {"yuv420p\n", 0} =
             Remote.cmd("ffprobe", [
               "-v",
               "error",
               "-select_streams",
               "v:0",
               "-show_entries",
               "stream=pix_fmt",
               "-of",
               "csv=p=0",
               image.uploaded_image
             ])
  end

  test "re-encodes H.264 flagged with BT.2020 colors" do
    upload = mov_upload("libx264")
    hdr = Briefly.create!(extname: ".mov")

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
               "-y",
               "-i",
               upload.path,
               "-c:v",
               "libx264",
               "-pix_fmt",
               "yuv420p",
               "-color_trc",
               "smpte2084",
               "-color_primaries",
               "bt2020",
               "-colorspace",
               "bt2020nc",
               "-movflags",
               "+write_colr",
               "-f",
               "mov",
               hdr
             ])

    assert {probe, 0} =
             Remote.cmd("ffprobe", [
               "-v",
               "error",
               "-select_streams",
               "v:0",
               "-show_entries",
               "stream=color_space",
               "-of",
               "json",
               hdr
             ])

    assert %{"streams" => [%{"color_space" => "bt2020nc"}]} = JSON.decode!(probe)

    changeset = Uploader.analyze_upload(%Image{}, %Upload{upload | path: hdr})
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)

    assert packet_hashes(hdr, "v:0") != packet_hashes(image.uploaded_image, "v:0")
  end

  test "re-encodes if an otherwise compatible MOV cannot be remuxed" do
    upload = mov_upload("libx264")

    patch(Remote, :cmd, fn command, args ->
      if command == "ffmpeg" and
           Enum.member?(Enum.chunk_every(args, 2, 1, :discard), ["-c", "copy"]) do
        {"", 1}
      else
        real(Remote).cmd(command, args)
      end
    end)

    changeset = Uploader.analyze_upload(%Image{}, upload)
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)

    assert packet_hashes(upload.path, "v:0") != packet_hashes(image.uploaded_image, "v:0")
  end

  test "rejects a corrupt MOV rather than storing it as MP4" do
    upload = mov_upload("libx264")
    File.write!(upload.path, binary_part(File.read!(upload.path), 0, 32))
    assert {:ok, "video/quicktime"} = Remote.get_mime(upload.path)

    changeset = Uploader.analyze_upload(%Image{}, upload)

    refute changeset.valid?
    assert {"could not be converted to MP4", _} = changeset.errors[:image]
  end

  test "converts a MOV used to replace an existing image" do
    image = %Image{image: "old.png", image_format: "png", image_mime_type: "image/png"}
    upload = mov_upload("libx264")

    changeset = Uploader.analyze_upload(image, upload)
    assert changeset.valid?
    replacement = Ecto.Changeset.apply_changes(changeset)

    assert replacement.image_format == "mp4"
    assert replacement.image_mime_type == "video/mp4"
    assert replacement.removed_image == "old.png"
    assert replacement.image_orig_sha512_hash == Sha512.file(upload.path)
  end

  test "rejects an oversized MOV before starting conversion" do
    path = Plug.Upload.random_file!("oversized-mov")
    {:ok, file} = :file.open(path, [:write, :binary, :raw])
    {:ok, 524_288_001} = :file.position(file, 524_288_001)
    :ok = :file.truncate(file)
    :ok = :file.close(file)
    patch(Remote, :get_mime, {:ok, "video/quicktime"})

    changeset = Uploader.analyze_upload(%Image{}, %Upload{path: path, filename: "large.mov"})

    refute changeset.valid?
    assert {"must be no larger than 500 MiB", _} = changeset.errors[:image_size]
    refute Enum.any?(history(Remote), &match?({:cmd, ["ffmpeg", _]}, &1))
  end

  test "preserves the first audio stream in the converted MP4" do
    upload = mov_upload("libx264")
    audio = Path.absname("test/support/fixtures/files/mov-silent-audio.mp4")
    with_audio = Briefly.create!(extname: ".mov")

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
               "-y",
               "-i",
               upload.path,
               "-i",
               audio,
               "-map",
               "0:v:0",
               "-map",
               "1:a:0",
               "-c",
               "copy",
               "-f",
               "mov",
               with_audio
             ])

    changeset = Uploader.analyze_upload(%Image{}, %Upload{upload | path: with_audio})
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)

    assert packet_hashes(with_audio, "v:0") != packet_hashes(image.uploaded_image, "v:0")

    assert {"aac\n", 0} =
             Remote.cmd("ffprobe", [
               "-v",
               "error",
               "-select_streams",
               "a:0",
               "-show_entries",
               "stream=codec_name",
               "-of",
               "csv=p=0",
               image.uploaded_image
             ])
  end

  test "preserves the displayed dimensions of a rotated MOV with non-square pixels" do
    upload = mov_upload("libx264")
    anamorphic = Briefly.create!(extname: ".mov")
    rotated = Briefly.create!(extname: ".mov")

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
               "-y",
               "-i",
               upload.path,
               "-vf",
               "setsar=2/1",
               "-c:v",
               "libx264",
               "-f",
               "mov",
               anamorphic
             ])

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
               "-y",
               "-display_rotation",
               "90",
               "-i",
               anamorphic,
               "-c",
               "copy",
               "-f",
               "mov",
               rotated
             ])

    changeset = Uploader.analyze_upload(%Image{}, %Upload{upload | path: rotated})
    assert changeset.valid?
    image = Ecto.Changeset.apply_changes(changeset)
    assert {image.image_width, image.image_height} == {240, 640}

    assert {:ok, %{dimensions: {240, 640}} = analysis} =
             Analyzers.analyze_path(image.uploaded_image)

    script = Mp4.process(analysis, image.uploaded_image, [])

    assert {:copy, preview, "rendered.png"} =
             Enum.find(script[:thumbnails], &match?({:copy, _, "rendered.png"}, &1))

    assert {"1 1", 0} =
             Remote.cmd("magick", [
               preview,
               "-format",
               "%[fx:p{120,10}.r > p{120,10}.b] %[fx:p{120,630}.b > p{120,630}.r]",
               "info:"
             ])
  end

  defp mov_upload(codec) do
    image = Briefly.create!(extname: ".png")
    video = Briefly.create!(extname: ".mov")

    assert {_, 0} =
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

    assert {_, 0} =
             Remote.cmd("ffmpeg", [
               "-loglevel",
               "error",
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
               codec,
               "-pix_fmt",
               "yuv420p",
               "-f",
               "mov",
               video
             ])

    assert {:ok, "video/quicktime"} = Remote.get_mime(video)
    %Upload{path: video, filename: "camera.mov"}
  end

  defp packet_hashes(path, stream) do
    assert {output, 0} =
             Remote.cmd("ffprobe", [
               "-v",
               "error",
               "-select_streams",
               stream,
               "-show_packets",
               "-show_entries",
               "packet=data_hash",
               "-show_data_hash",
               "sha256",
               "-of",
               "json",
               path
             ])

    %{"packets" => packets} = JSON.decode!(output)
    assert packets != []
    Enum.map(packets, &Map.fetch!(&1, "data_hash"))
  end
end
