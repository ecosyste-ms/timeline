class EventsController < ApplicationController
  def index
    return redirect_to event_path(params[:id]) if params[:id].present?

    @title = "Recent #{params[:event_type].try(:titleize) || 'Event'}s - Ecosyste.ms: Timeline"
    @scope = Event.visible.order('id DESC').limit(30)
    @scope = @scope.where(event_type: params[:event_type]) if params[:event_type].present?

    if params[:before].present?
      @scope = @scope.where('events.id < ?', params[:before])
    end

    if params[:after].present?
      @scope = @scope.where('events.id > ?', params[:after])
    end

    @events = @scope.order('id DESC').load
    render "events/feed" if request.format.atom?
  end

  def show
    @repository = params[:id]
    path_format = request.path_parameters[:format]
    if path_format.present? && !%w[html atom].include?(path_format)
      @repository = "#{@repository}.#{path_format}"
      request.path_parameters = request.path_parameters.merge(id: @repository).except(:format)
      request.format = :html
      self.formats = [:html]
    end

    first_event = Event.visible.where(repository: @repository).first
    raise ActiveRecord::RecordNotFound if first_event.nil?

    @events = Event.visible.where(repository: @repository).order('id DESC').limit(30)

    @year = DateTime.parse("#{params[:year]}/1/1") rescue Time.now.year
    @title = @repository + " Events in #{@year.year} - Ecosyste.ms: Timeline"
    start_time = @year.beginning_of_year
    end_time = @year.end_of_year

    @events = @events.where(event_type: params[:event_type]) if params[:event_type].present?

    @events = @events.where('created_at between ? and ?', start_time, end_time)

    if params[:before]
      @events = @events.where('events.id < ?', params[:before]).order('id DESC')
    end

    @events = @events.load
    render "events/feed" if request.format.atom?
  end

  def user
    @actor = params[:id]
    raise ActiveRecord::RecordNotFound if HiddenUser.hidden?(@actor)

    @events = Event.visible.where(actor: @actor).order('id DESC').limit(30)

    @year = DateTime.parse("#{params[:year]}/1/1") rescue Time.now.year
    @title = @actor + " Events in #{@year.year} - Ecosyste.ms: Timeline"
    start_time = @year.beginning_of_year
    end_time = @year.end_of_year


    @events = @events.where(event_type: params[:event_type]) if params[:event_type].present?

    @events = @events.where('created_at between ? and ?', start_time, end_time)

    if params[:before]
      @events = @events.where('events.id < ?', params[:before]).order('id DESC')
    end

    @events = @events.load
    render "events/feed" if request.format.atom?
  end
end
