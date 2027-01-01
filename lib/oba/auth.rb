require "bcrypt"

module Oba
  # Login logic. The app owns the pages and the User model; this file owns the security rules.
  # Only hashes of session, email and API tokens are stored, so a leaked database can't be used to log in.
  module Auth
    METHODS = %i[password magic_link].freeze # logins from other services are in login.rb
    LIFETIME = 30 * 24 * 60 * 60
    MAX_PASSWORD_BYTES = 72 # bcrypt ignores everything after this
    TOKENS = { login: 15 * 60, verify: 24 * 60 * 60, reset: 60 * 60 }.freeze

    class << self
      # --- logins ---

      # A new session ID is made at every login, so an ID planted before login is worthless.
      def login(request, user)
        logout(request)
        token = SecureRandom.urlsafe_base64(32)
        now = Time.now
        Database::Session.create!(token_hash: hash(token), user_id: user.id, confirmed_at: now, expires_at: now + LIFETIME)
        request.session["login"] = token
        request.forget_user
        user
      end

      def logout(request)
        token = request.session.delete("login")
        Database::Session.where(token_hash: hash(token)).delete_all if token
        request.forget_user
      end

      def find_session(request)
        token = request.env["oba.test_login"] || request.session["login"]
        return nil unless token
        row = Database::Session.find_by(token_hash: hash(token), expires_at: Time.now..)
        # Active users stay logged in: once a day, the end moves forward.
        row.update!(expires_at: Time.now + LIFETIME) if row && row[:expires_at] < Time.now + LIFETIME - 24 * 60 * 60
        row
      end

      # The user proved who they are again, so `access :recent` pages open.
      def confirm(request)
        row = request.login_session or return
        row.update!(confirmed_at: Time.now)
        request.forget_user
      end

      def end_sessions(user, except: nil)
        Database::Session.where(user_id: user.id).where.not(id: except&.id).delete_all
      end

      # --- passwords ---

      def hash_password(password)
        raise ArgumentError, "the password is longer than #{MAX_PASSWORD_BYTES} bytes" if password.bytesize > MAX_PASSWORD_BYTES
        BCrypt::Password.create(password, cost: Oba.test? ? BCrypt::Engine::MIN_COST : 12).to_s
      end

      def password?(user, password)
        # Always do the slow work, so the answer takes as long for an unknown email.
        stored = user&.password_hash || dummy
        matches = BCrypt::Password.new(stored) == password.to_s
        matches && !user&.password_hash.nil? && password.to_s.bytesize <= MAX_PASSWORD_BYTES
      end

      # The user with this email and password, or nil.
      def check(email, password)
        user = ::User.find_by(email: normalize(email))
        password?(user, password) ? user : nil
      end

      def set_password(user, password) = user.update!(password_hash: hash_password(password))
      def normalize(email) = email.to_s.strip.downcase

      # --- links sent by email ---

      # Returns a token for a link. Purposes: :login, :verify and :reset.
      def create_token(purpose, email:, user: nil)
        token = SecureRandom.urlsafe_base64(32)
        Database::AuthToken.create!(token_hash: hash(token), purpose: purpose.to_s, email: normalize(email), user_id: user&.id,
          expires_at: Time.now + TOKENS.fetch(purpose))
        token
      end

      def peek_token(purpose, token)
        Database::AuthToken.find_by(token_hash: hash(token), purpose: purpose.to_s, expires_at: Time.now..)
      end

      # Uses a token. Works once, even if two requests arrive together.
      def use_token(purpose, token)
        row = peek_token(purpose, token) or return nil
        Database::AuthToken.delete(row.id) == 1 ? row : nil
      end

      # Opens the account for someone who proved that they own this email.
      # Finds or creates the user.
      def user_for_proven_email(email)
        ActiveRecord::Base.transaction do
          email = normalize(email)
          user = ::User.find_by(email:)
          if user.nil?
            ::User.create!(email:, verified_at: Time.now)
          else
            claim(user)
          end
        end
      end

      # An unverified account may have been made by someone else with this person's email. Its password,
      # sessions and linked logins are removed, or the other person would share the account.
      def claim(user)
        return user if user.verified_at
        end_sessions(user)
        Database::Identity.where(user_id: user.id).delete_all
        end_api_tokens(user)
        user.update!(verified_at: Time.now, password_hash: nil)
        user
      end

      # Sets a new password from a reset link, and ends every session of that user.
      def reset_password(token, password)
        password_hash = hash_password(password)
        ActiveRecord::Base.transaction do
          row = use_token(:reset, token)
          user = row && ::User.find_by(email: row[:email])
          next nil unless user
          claim(user)
          end_sessions(user)
          user.update!(password_hash:)
          user
        end
      end

      # Verifies the email of the logged-in user only. If anyone could do it by opening the link, the owner
      # of an address could verify an account that someone else made with it.
      def verify_email(user, token)
        row = peek_token(:verify, token)
        return false unless row && row[:user_id] == user.id && row[:email] == user.email
        use_token(:verify, token)
        user.update!(verified_at: Time.now) unless user.verified_at
        true
      end

      # --- API tokens ---

      # Returns the token. It is shown once and can't be read again.
      def create_api_token(user, name:, expires_at: nil)
        token = "oba_#{SecureRandom.urlsafe_base64(32)}"
        Database::APIToken.create!(token_hash: hash(token), user_id: user.id, name:, expires_at:)
        token
      end

      # Ends the token of this request, or all tokens of a user, also those of connected programs.
      def end_api_token(request) = Database::APIToken.where(token_hash: hash(bearer(request))).delete_all

      def end_api_tokens(user)
        Database::APIToken.where(user_id: user.id).delete_all
        OAuth.end_all(user)
      end

      def api_user(request)
        token = bearer(request) or return nil
        return OAuth.user(request, token) if token.start_with?(OAuth::PREFIX)
        row = Database::APIToken.find_by(token_hash: hash(token))
        return nil if row.nil? || (row[:expires_at] && row[:expires_at] < Time.now)
        row.update!(last_used_at: Time.now) if row[:last_used_at].nil? || row[:last_used_at] < Time.now - 60
        ::User.find_by(id: row[:user_id])
      end

      def clean
        return unless Oba.app!.user_model? # an app without login has none of these tables
        Database::Session.where(expires_at: ...Time.now).delete_all
        Database::AuthToken.where(expires_at: ...Time.now).delete_all
        Database::APIToken.where(expires_at: ...Time.now).delete_all
        OAuth.clean
      end

      private

      def bearer(request) = request.env["HTTP_AUTHORIZATION"].to_s[/\ABearer (\S+)\z/i, 1]
      def hash(token) = Digest::SHA256.hexdigest(token.to_s)
      def dummy = @dummy ||= hash_password("nobody has this password")
    end
  end
end
