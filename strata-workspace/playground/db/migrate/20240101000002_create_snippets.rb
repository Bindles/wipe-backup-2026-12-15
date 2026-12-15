class CreateSnippets < ActiveRecord::Migration[7.1]
  def change
    create_table :snippets do |t|
      t.string :slug, null: false
      t.references :user, null: true, foreign_key: true
      t.string :title
      t.string :language, null: false
      t.text :code, null: false
      t.timestamps
    end
    add_index :snippets, :slug, unique: true
  end
end
