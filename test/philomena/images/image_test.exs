defmodule Philomena.Images.ImageTest do
  use ExUnit.Case, async: true

  alias Philomena.Images.Image

  @max_upload_size 524_288_000

  test "accepts MP4 uploads up to 500 MiB" do
    changeset = Image.image_changeset(%Image{}, image_attrs("video/mp4", @max_upload_size))

    assert changeset.valid?
  end

  test "reports the MP4 upload limit in a field error" do
    changeset = Image.image_changeset(%Image{}, image_attrs("video/mp4", @max_upload_size + 1))

    assert {"must be no larger than 500 MiB", _opts} = changeset.errors[:image_size]
  end

  test "allows non-MP4 uploads up to 500 MiB" do
    changeset = Image.image_changeset(%Image{}, image_attrs("image/png", @max_upload_size))

    assert changeset.valid?
  end

  test "reports the same 500 MiB limit for non-MP4 uploads" do
    changeset = Image.image_changeset(%Image{}, image_attrs("image/png", @max_upload_size + 1))

    assert {"must be no larger than 500 MiB", _opts} = changeset.errors[:image_size]
  end

  defp image_attrs(mime_type, size) do
    format = if mime_type == "video/mp4", do: "mp4", else: "png"

    %{
      image: "test.#{format}",
      image_name: "test.#{format}",
      image_width: 1920,
      image_height: 1080,
      image_size: size,
      image_orig_size: size,
      image_format: format,
      image_mime_type: mime_type,
      image_aspect_ratio: 1920 / 1080,
      image_duration: 1.0,
      image_orig_sha512_hash: "original-hash",
      image_sha512_hash: "hash",
      uploaded_image: "/tmp/test.#{format}",
      image_is_animated: mime_type == "video/mp4"
    }
  end
end
