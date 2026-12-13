class IndexPublicListings < ActiveRecord::Migration[8.1]
  def change
    add_index :channels, [:created_at, :id], order: { created_at: :desc, id: :asc },
      name: :index_channels_on_directory_order
    add_index :publications, [:published_at, :id], order: { published_at: :desc, id: :desc },
      name: :index_publications_on_feed_order
    add_index :publications, [:channel_id, :published_at, :id], order: { published_at: :desc, id: :desc },
      name: :index_publications_on_channel_feed_order
  end
end
