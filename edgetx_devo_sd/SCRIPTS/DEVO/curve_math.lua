-- Preview native point curves, including unsaved edits. Coordinates in percent.
local M={}

function M.prepare(c)
  local x,y,n=c.x or {},c.y,#c.y
  if not c.x then
    for i=1,n do x[i]=-100+200*(i-1)/(n-1) end
  end
  local slopes
  if c.smooth then
    -- EdgeTX curves.cpp: use one-sided slopes at the ends. At a turning
    -- point the tangent is horizontal, elsewhere limit it to avoid overshoot.
    slopes={}
    local prev
    for i=1,n-1 do
      local dx=c.x and x[i+1]-x[i] or math.floor(200/(n-1))
      local d=dx>0 and (y[i+1]-y[i])/dx or 0
      if i==1 then slopes[i]=d
      elseif prev*d<=0 then slopes[i]=0
      else
        local avg=(prev+d)/2
        local limit=3*math.min(math.abs(prev),math.abs(d))
        slopes[i]=math.max(-limit,math.min(limit,avg))
      end
      prev=d
    end
    slopes[n]=prev
  end
  return {x=x,y=y,slopes=slopes}
end

local function segment(c,i,t)
  local a,b=c.y[i],c.y[i+1]
  if not c.slopes then return a+(b-a)*t end
  local dx=c.x[i+1]-c.x[i]
  -- Cubic Hermite basis, with slopes scaled to the current interval.
  return a+(b-a)*t*t*(3-2*t)+dx*t*(1-t)*((1-t)*c.slopes[i]-t*c.slopes[i+1])
end

function M.value(c,u)
  local x=c.x
  if u<=x[1] then return c.y[1] end
  for i=1,#x-1 do
    if u<=x[i+1] then return segment(c,i,(u-x[i])/(x[i+1]-x[i])) end
  end
  return c.y[#x]
end

-- Always visit every control point, even with unevenly spaced custom X.
function M.trace(c,width,plot,mayClip)
  plot(c.x[1],c.y[1])
  for i=1,#c.x-1 do
    local dx=c.x[i+1]-c.x[i]
    local steps=(c.slopes or mayClip) and math.max(2,math.ceil(width*dx/600)) or 1
    for j=1,steps do
      local t=j/steps
      plot(c.x[i]+dx*t,segment(c,i,t))
    end
  end
end
-- Re-sample from the original shape while browsing counts. For custom X,
-- retain existing knots when expanding and remove the least significant
-- interior point first when reducing. The endpoints are always preserved.
M.minPoints,M.maxPoints=2,17
function M.resize(c,n)
  n=math.max(M.minPoints,math.min(n,M.maxPoints))
  local result={name=c.name,type=c.type,smooth=c.smooth,points=n,y={}}
  local y=result.y
  local source=M.prepare(c)
  local function sample(x)
    return math.max(-100,math.min(100,math.floor(M.value(source,x)+0.5)))
  end
  if not c.x then
    for i=1,n do
      y[i]=n==#c.y and c.y[i] or sample(-100+200*(i-1)/(n-1))
    end
  else
    local x={}
    result.x=x
    for i=1,#c.y do x[i],y[i]=c.x[i],c.y[i] end
    while #x<n do
      local at=1
      for i=2,#x-1 do
        if x[i+1]-x[i]>x[at+1]-x[at] then at=i end
      end
      local mid=math.floor((x[at]+x[at+1])/2)
      table.insert(x,at+1,mid)
      table.insert(y,at+1,sample(mid))
    end
    while #x>n do
      local at,least=2,math.huge
      for i=2,#x-1 do
        local error=math.abs((y[i]-y[i-1])*(x[i+1]-x[i-1])-
                             (y[i+1]-y[i-1])*(x[i]-x[i-1]))
        if error<least then at,least=i,error end
      end
      table.remove(x,at)
      table.remove(y,at)
    end
  end
  return result
end
return M
