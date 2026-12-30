access :public
show hello: :string
load { { hello: "</script><script>alert(1)</script>" } }
