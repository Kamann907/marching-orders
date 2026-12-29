-- The two calls of the game's C_EncodingUtil that Core/Ways.lua needs, for running outside the game: base64 and zlib, in plain Lua
-- (through lua-zlib when it's installed, which is much quicker).
local byte, char, floor, concat = string.byte, string.char, math.floor, table.concat
local B = {}
for i = 1, 64 do B[byte("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", i)] = i - 1 end

local function Decode(t)
	local out, n = {}, 0
	for i = 1, #t, 4 do
		local a, b, c, d = byte(t, i, i + 3)
		local v = B[a] * 262144 + B[b] * 4096 + (B[c] or 0) * 64 + (B[d] or 0)
		n = n + 1
		out[n] = char(floor(v / 65536), floor(v / 256) % 256, v % 256):sub(1, B[d] and 3 or B[c] and 2 or 1)
	end
	return concat(out)
end

local function Tree(lengths, n) -- canonical Huffman codes: { [length] = { [code] = symbol } }
	local count, code, next_, tree = {}, 0, {}, {}
	for i = 0, n - 1 do local l = lengths[i] or 0 if l > 0 then count[l] = (count[l] or 0) + 1 end end
	for l = 1, 15 do code = (code + (count[l - 1] or 0)) * 2 next_[l] = code tree[l] = {} end
	for i = 0, n - 1 do local l = lengths[i] or 0 if l > 0 then tree[l][next_[l]] = i next_[l] = next_[l] + 1 end end
	return tree
end

local LB, LE, DB, DE = {}, {}, {}, {}
do
	local b = 3
	for i = 0, 27 do local e = i < 8 and 0 or floor(i / 4) - 1 LB[i], LE[i] = b, e b = b + 2 ^ e end
	LB[28], LE[28] = 258, 0
	b = 1
	for i = 0, 29 do local e = i < 4 and 0 or floor(i / 2) - 1 DB[i], DE[i] = b, e b = b + 2 ^ e end
end

local function Inflate(s)
	local pos, buf, have = 3, 0, 0 -- (two bytes of zlib header)
	local function Bits(n)
		while have < n do buf = buf + byte(s, pos) * 2 ^ have pos, have = pos + 1, have + 8 end
		local v = buf % 2 ^ n
		buf, have = (buf - v) / 2 ^ n, have - n
		return v
	end
	local function Symbol(tree)
		local code = 0
		for l = 1, 15 do
			code = code * 2 + Bits(1)
			local v = tree[l][code]
			if v then return v end
		end
		error("bad code")
	end
	local out, n = {}, 0 -- bytes
	repeat
		local last, kind = Bits(1), Bits(2)
		if kind == 0 then
			buf, have = 0, 0
			local len = byte(s, pos) + 256 * byte(s, pos + 1)
			pos = pos + 4
			for i = 0, len - 1 do n = n + 1 out[n] = byte(s, pos + i) end
			pos = pos + len
		else
			local lit, dist
			if kind == 1 then
				local l, d = {}, {}
				for i = 0, 287 do l[i] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8 end
				for i = 0, 29 do d[i] = 5 end
				lit, dist = Tree(l, 288), Tree(d, 30)
			else
				local hl, hd, hc = Bits(5) + 257, Bits(5) + 1, Bits(4) + 4
				local c, order = {}, { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }
				for i = 1, hc do c[order[i]] = Bits(3) end
				local codes, l, i = Tree(c, 19), {}, 0
				while i < hl + hd do
					local v = Symbol(codes)
					if v < 16 then l[i] = v i = i + 1
					else
						local r = v == 16 and Bits(2) + 3 or v == 17 and Bits(3) + 3 or Bits(7) + 11
						local w = v == 16 and l[i - 1] or 0
						for _ = 1, r do l[i] = w i = i + 1 end
					end
				end
				local d = {}
				for j = 0, hd - 1 do d[j] = l[hl + j] end
				lit, dist = Tree(l, hl), Tree(d, hd)
			end
			while true do
				local v = Symbol(lit)
				if v < 256 then n = n + 1 out[n] = v
				elseif v == 256 then break
				else
					local len = LB[v - 257] + Bits(LE[v - 257])
					local d = Symbol(dist)
					local back = DB[d] + Bits(DE[d])
					for _ = 1, len do n = n + 1 out[n] = out[n - back] end
				end
			end
		end
	until last == 1
	local parts = {}
	for i = 1, n, 4000 do parts[#parts + 1] = char(unpack(out, i, math.min(n, i + 3999))) end
	return concat(parts)
end

local ok, zlib = pcall(require, "zlib")
return { DecodeBase64 = Decode, DecompressString = ok and function(s) return (zlib.inflate()(s)) end or Inflate, Inflate = Inflate }
