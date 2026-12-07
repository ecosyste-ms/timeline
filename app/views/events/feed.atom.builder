xml.instruct!
xml.feed(xmlns: "http://www.w3.org/2005/Atom") do
  feed_url = event_listing_url(format: :atom)
  xml.id feed_url
  xml.title event_feed_title
  xml.updated (@events.map(&:created_at).max || Time.at(0)).utc.iso8601
  xml.author { xml.name "ecosyste.ms" }
  xml.link rel: "self", href: feed_url, type: "application/atom+xml"
  xml.link rel: "alternate", href: event_listing_url, type: "text/html"

  @events.each do |event|
    xml.entry do
      xml.id "tag:timeline.ecosyste.ms,2022:events/#{event.id}"
      xml.title event.title
      xml.link href: (event.html_url.presence || event_listing_url)
      xml.updated event.created_at.utc.iso8601
      xml.published event.created_at.utc.iso8601
    end
  end
end
