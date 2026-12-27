# frozen_string_literal: true

# Gives the text that a page shows for an error of the application.
# The page shows a general message, and the log has the detail of the error.
# In development, the text also names the cause, so the developer sees it on the page.
module PageError
  def self.text(general, cause)
    Rails.env.development? ? "#{general} (#{cause.truncate(300)})" : general
  end
end
