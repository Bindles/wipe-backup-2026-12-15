class CreateRuns < ActiveRecord::Migration[7.1]
  def change
    create_table :runs do |t|
      t.references :user, null: true, foreign_key: true
      t.string :language, null: false
      t.text :code, null: false
      t.text :stdout
      t.text :stderr
      t.integer :exit_code
      t.timestamps
    end
  end
end
