defmodule Philomena.Images.ThumbnailerTest do
  use ExUnit.Case, async: false
  use Patch

  alias Philomena.Images
  alias Philomena.Images.Image
  alias Philomena.Images.Thumbnailer
  alias Philomena.Repo
  alias PhilomenaMedia.Analyzers
  alias PhilomenaMedia.Analyzers.Result
  alias PhilomenaMedia.Objects
  alias PhilomenaMedia.Processors

  test "selects video sizes using analyzed dimensions instead of stale database dimensions" do
    image = %Image{
      id: 1,
      image_format: "mp4",
      image_width: 900,
      image_height: 1000,
      duplication_checked: true,
      created_at: ~U[2026-01-01 00:00:00Z]
    }

    analysis = %Result{mime_type: "video/mp4", dimensions: {1600, 1000}}

    patch(Repo, :get!, image)
    patch(Objects, :download_file, :ok)
    patch(Analyzers, :analyze_path, {:ok, analysis})
    patch(Processors, :process, [])
    patch(Processors, :post_process, [])
    patch(Images, :update_thumbnail_metadata!, :ok)

    refute Keyword.has_key?(Thumbnailer.generated_sizes(image), :tall)
    Thumbnailer.generate_thumbnails(image.id)

    assert [{:process, [^analysis, _file, sizes]}] =
             Enum.filter(history(Processors), &match?({:process, _}, &1))

    assert Keyword.has_key?(sizes, :tall)

    assert Enum.any?(history(Images), fn
             {:update_thumbnail_metadata!, [^image, attrs, :thumbnail]} ->
               attrs["image_width"] == 1600 and attrs["image_height"] == 1000 and
                 attrs["image_aspect_ratio"] == 1.6

             _ ->
               false
           end)
  end
end
