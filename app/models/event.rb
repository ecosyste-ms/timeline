class Event < ApplicationRecord
  scope :visible, -> {
    where(<<~SQL.squish)
      NOT EXISTS (
        SELECT 1
        FROM hidden_users
        WHERE hidden_users.login = lower(events.actor)
           OR hidden_users.login = lower(events.owner)
      )
    SQL
  }

  def self.import_from_folder(folder_path)
    starts = Time.now
    Dir["#{folder_path}/*.json.gz"].each do |path|
      puts "Importing #{path}"
      Event.import_from_file(path)
    end
    ends = Time.now
    puts "Finished all: #{ends - starts} seconds"
  end

  def self.import_from_url(url)
    filename = url.split('/').last
    i = Import.find_by_filename(filename)
    if i
      puts "Already imported #{i.event_count} from #{filename}"
      return 
    end

    begin
      gz =  URI.open(url)
      Event.import_batch(gz, filename)
    rescue OpenURI::HTTPError => error
      response = error.io
      puts response.status
    end
  end

  def self.import_from_file(filepath)
    filename = filepath.split('/').last
    i = Import.find_by_filename(filename)
    if i
      puts "Already imported #{i.event_count} from #{filename}"
      return 
    end
    gz =  File.open(filepath)
    Event.import_batch(gz, filename)
    gz.close unless gz.nil? or gz.closed?
    File.delete(filepath) if File.exist?(filepath)
  end

  def self.import_batch(gz, filename)
    starts = Time.now
    js = Zlib::GzipReader.new(gz).read
    batch_size = 2000
    events = []
    repo_names = Set.new
    hidden_logins = HiddenUser.pluck(:login).to_set
    count = 0
    begin
      Oj.load(js) do |event_json|
        event = Event.format_event(event_json)
        next if Event.hidden_event?(event, hidden_logins)

        events << event
        repo_names << event_json['repo']['name'] if pingable_event_types.include?(event_json['type'])
        if events.length >= batch_size
          count += 1
          Event.insert_all(events) if events.any?
          events = []
        end
      end
      count = (count*batch_size) + events.length
      Event.insert_all(events) if events.any?
      ends = Time.now
      puts "Finished: #{ends - starts} seconds"
      Import.create(filename: filename, event_count: count)
      # ping_repos(repo_names.to_a)
    rescue Oj::ParseError
      puts "Invalid JSON in #{filename}"
    end
  end

  def self.format_event(event_json)
    repo_name = event_json.dig('repo', 'name')
    {
      id: event_json['id'],
      actor: event_json.dig('actor', 'login'),
      event_type: event_json['type'],
      repository: repo_name,
      owner: repo_name&.split('/')&.first,
      payload: event_json['payload'],
      created_at: event_json['created_at']
    }
  end

  def self.hidden_event?(event, hidden_logins = HiddenUser.pluck(:login).to_set)
    hidden_logins.include?(event[:actor]&.downcase) || hidden_logins.include?(event[:owner]&.downcase)
  end

  def self.download_last_day
    start_time = 1.day.ago
    end_time = Time.now
    hours = []
    
    while start_time <= end_time
      hours.push({year: start_time.year, month: start_time.month, day: start_time.day, hour: start_time.hour})
      start_time += 1.hour
    end

    urls = hours.map do |hour|
      "https://data.gharchive.org/#{hour[:year]}-#{hour[:month].to_s.rjust(2, "0")}-#{hour[:day].to_s.rjust(2, "0")}-#{hour[:hour]}.json.gz"
    end

    urls.each do |url|
      import_from_url(url)
    end
  end

  def self.pingable_event_types
    ['PushEvent']
  end

  def self.ping_repos(names)
    puts "pinging #{names.length} repos"

    conn = Faraday.new(:url => "https://repos.ecosyste.ms") do |faraday|
      faraday.adapter :typhoeus
      faraday.headers['User-Agent'] = 'timeline.ecosyste.ms'
    end
    
    manager = Typhoeus::Hydra.new(:max_concurrency => 20)

    conn.in_parallel(manager) do
      names.each do |name|
        conn.get("api/v1/hosts/GitHub/repositories/#{name}/ping") rescue nil
      end
    end
  end

  def title
    "#{actor} #{action_text} #{repository}".squish
  end

  def html_url
    case event_type
    when 'WatchEvent'
      "https://github.com/#{repository}/stargazers"
    when "CreateEvent"
      if payload['ref_type'] == 'repository'
        "https://github.com/#{repository}"
      else
        "https://github.com/#{repository}/tree/#{payload['ref']}"
      end
    when "CommitCommentEvent"
      payload['comment']['html_url']
    when "ReleaseEvent"
      payload['release']['html_url']
    when "IssuesEvent"
      payload['issue']['html_url']
    when "DeleteEvent"
      "https://github.com/#{repository}"
    when "IssueCommentEvent"
      payload['comment']['html_url']
    when "PublicEvent"
      "https://github.com/#{repository}"
    when "PushEvent"
      "https://github.com/#{repository}/commits/#{payload['ref'].gsub("refs/heads/", '')}"
    when "PullRequestReviewCommentEvent"
      payload['comment']['html_url']
    when "PullRequestReviewEvent"
      payload['review']['html_url']
    when "PullRequestEvent"
      payload['pull_request']['html_url']
    when "ForkEvent"
      payload['forkee']['html_url']
    when 'MemberEvent'
      "https://github.com/#{payload['member']['login']}"
    when 'GollumEvent'
      payload['pages'].first['html_url']
    when 'DiscussionEvent'
      payload['discussion']['html_url']
    when 'DiscussionCommentEvent'
      payload['comment']['html_url']
    end
  end

  def action_text
    case event_type
    when 'WatchEvent'
      'starred'
    when "CreateEvent"
      if payload['ref_type'] == 'repository'
        "created a #{payload['ref_type']}: "
      else
        "created a #{payload['ref_type']} on"
      end
    when "CommitCommentEvent"
      'commented on a commit on'
    when "ReleaseEvent"
      "#{payload['action']} a release on"
    when "IssuesEvent"
      "#{payload['action']} an issue on"
    when "DeleteEvent"
      "deleted a #{payload['ref_type']} on"
    when "IssueCommentEvent"
      if payload['issue']['pull_request'].present?
        "#{payload['action']} a comment on a pull request on"
      else
        "#{payload['action']} a comment on an issue on"
      end
    when "PublicEvent"
      'open sourced'
    when "PushEvent"
      "pushed #{ActionController::Base.helpers.pluralize(payload['size'], 'commit')} to #{payload['ref'].gsub("refs/heads/", '')} on"
    when "PullRequestReviewCommentEvent"
      "#{payload['action']} a review comment on a pull request on"
    when "PullRequestReviewEvent"
      "#{payload['action']} a review on a pull request on"
    when "PullRequestEvent"
      if payload['pull_request']['draft']
        "#{payload['action']} a draft pull request on"
      else
        "#{payload['action']} a pull request on"
      end
    when "ForkEvent"
      'forked'
    when 'MemberEvent'
      "#{payload['action']} #{payload['member']['login']} to"
    when 'GollumEvent'
      "#{payload['pages'].first['action']} a wiki page on"
    when 'DiscussionEvent'
      case payload['action']
      when 'answered'
        'answered a discussion on'
      else
        "#{payload['action']} a discussion on"
      end
    when 'DiscussionCommentEvent'
      "#{payload['action']} a comment on a discussion on"
    end
  end
end
