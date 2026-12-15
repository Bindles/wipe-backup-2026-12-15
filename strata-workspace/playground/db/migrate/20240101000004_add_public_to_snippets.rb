class AddPublicToSnippets < ActiveRecord::Migration[7.1]
  def change
    # Named is_public rather than public: `snippet.public` would collide with Module#public.
    add_column :snippets, :is_public, :boolean, default: true, null: false
  end
end
