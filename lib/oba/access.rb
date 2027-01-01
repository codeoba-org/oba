module Oba
  # Who can open a route. Without an `access` line, pages need a login and the API needs a token.
  module Access
    SIMPLE = %i[public user guest verified recent].freeze
    RECENT = 15 * 60

    class << self
      def parse(rule, options)
        if rule
          raise ArgumentError, "access #{rule.inspect} is unknown. Use #{SIMPLE.map(&:inspect).join(", ")}, role: or plan:." unless SIMPLE.include?(rule)
          { rule => true }
        else
          unknown = options.keys - %i[role plan]
          raise ArgumentError, "access has an unknown option: #{unknown.join(", ")}" if unknown.any? || options.empty?
          options
        end
      end

      def rule_for(route)
        route.handler.access_rule || { (route.side == :api ? :token : :user) => true }
      end

      def describe(rule)
        name, value = rule.first
        value == true ? name.to_s : "#{name}: #{Array(value).join(", ")}"
      end

      # Raises or stops the handler if the visitor may not continue.
      def check!(rule, handler)
        name, value = rule.first
        return if name == :public
        request = handler.request
        user = request.user
        if name == :guest
          return if user.nil?
          raise HTTPError.new(403) if request.api?
          return handler.send(:redirect, "/")
        end
        return ask_for_login(handler) if user.nil?
        return if %i[user token].include?(name)
        return if name == :verified && user.verified_at
        case name
        when :verified then request.api? ? raise(HTTPError.new(403)) : handler.send(:redirect, "/verify")
        when :recent
          return if request.api? || request.login_session[:confirmed_at] > Time.now - RECENT
          handler.send(:remember_page)
          handler.send(:redirect, "#{Oba.app!.login_path}/confirm")
        when :role then raise HTTPError.new(403) unless Array(value).map(&:to_s).include?(user.role.to_s)
        when :plan
          require "oba/stripe"
          return if Stripe.on_plan?(user, value)
          request.api? ? raise(HTTPError.new(403)) : handler.send(:redirect, Stripe.pricing_path)
        end
      end

      private

      def ask_for_login(handler)
        raise HTTPError.new(401, headers: { "www-authenticate" => handler.send(:challenge) }) if handler.request.api?
        handler.send(:remember_page)
        handler.send(:redirect, Oba.app!.login_path)
      end
    end
  end
end
