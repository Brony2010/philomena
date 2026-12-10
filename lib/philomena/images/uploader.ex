defmodule Philomena.Images.Uploader do
  @moduledoc """
  Upload and processing callback logic for Images.
  """

  alias Philomena.Images.Thumbnailer
  alias Philomena.Images.Image
  alias Philomena.Images.Mov
  alias PhilomenaMedia.Uploader

  def analyze_upload(image, upload) do
    changeset = Uploader.analyze_upload(image, "image", upload, &Image.image_changeset/2)

    if Ecto.Changeset.get_change(changeset, :image_mime_type) == "video/quicktime" do
      Mov.analyze_upload(image, upload)
    else
      changeset
    end
  end

  def persist_upload(image) do
    Thumbnailer.upload_file(image, image.uploaded_image, "full.#{image.image_format}")
  end
end
