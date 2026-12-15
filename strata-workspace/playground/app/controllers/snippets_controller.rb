class SnippetsController < ApplicationController
  def index
    scope = current_user ? current_user.snippets : Snippet.publicly_visible
    render json: scope.order(created_at: :desc).limit(25).map { |s| snippet_json(s) }
  end

  def create
    return render json: { error: 'login required' }, status: 401 unless current_user

    snippet = Snippet.new(
      user: current_user,
      title: params[:title].presence || 'untitled',
      language: params[:language],
      code: params[:code],
      is_public: flag?('public', true)
    )

    if snippet.save
      render json: snippet_json(snippet), status: :created
    else
      render json: { error: snippet.errors.full_messages.first }, status: 422
    end
  end

  def show
    snippet = Snippet.find_by(slug: params[:slug])
    unless snippet && (snippet.is_public || snippet.user_id == current_user&.id)
      render json: { error: 'snippet not found' }, status: 404
      return
    end
    render json: snippet_json(snippet)
  end

  def update
    return render json: { error: 'login required' }, status: 401 unless current_user

    snippet = current_user.snippets.find_by(slug: params[:slug])
    unless snippet
      render json: { error: 'snippet not found or access denied' }, status: 404
      return
    end

    # The client posts flat JSON, so permit at the top level rather than params[:snippet].
    if snippet.update(allowed_params)
      render json: snippet_json(snippet)
    else
      render json: { error: snippet.errors.full_messages.first }, status: 422
    end
  end

  def destroy
    return render json: { error: 'login required' }, status: 401 unless current_user

    snippet = current_user.snippets.find_by(slug: params[:slug])
    unless snippet
      render json: { error: 'snippet not found or access denied' }, status: 404
      return
    end

    snippet.destroy
    head :no_content
  end

  private

  def allowed_params
    permitted = params.permit(:title, :language, :code)
    permitted[:is_public] = flag?('public', snippet_public_default) if params.key?(:public)
    permitted
  end

  def snippet_public_default
    true
  end

  def flag?(name, default)
    value = params[name]
    return default if value.nil?
    ActiveRecord::Type::Boolean.new.cast(value)
  end

  # `code` is included because the drawer loads a snippet straight into the editor.
  def snippet_json(snippet)
    {
      id: snippet.id, slug: snippet.slug, title: snippet.title, language: snippet.language,
      code: snippet.code, public: snippet.is_public, created_at: snippet.created_at
    }
  end
end
