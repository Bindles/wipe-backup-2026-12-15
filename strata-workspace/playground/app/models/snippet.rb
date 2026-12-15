class Snippet < ApplicationRecord
  belongs_to :user, optional: true

  before_validation :generate_slug, on: :create

  validates :slug, presence: true, uniqueness: true
  validates :language, presence: true, inclusion: { in: %w[ruby cpp] }
  validates :code, presence: true, length: { maximum: 100_000 }
  validates :is_public, inclusion: { in: [true, false] }

  # `public` is a Ruby keyword, so the column is is_public and the scope is named around it.
  scope :publicly_visible, -> { where(is_public: true) }

  private

  def generate_slug
    return if slug.present?
    self.slug = SecureRandom.hex(6)
  end
end
