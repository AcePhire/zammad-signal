local http = require("http")
local json = require("json")

ZAMMAD_NGINX_HOST = os.getenv("ZAMMAD_NGINX_HOST")
ZAMMAD_NGINX_PORT = os.getenv("ZAMMAD_NGINX_PORT")
ZAMMAD_AUTH_TOKEN = os.getenv("ZAMMAD_AUTH_TOKEN")
GROUP = os.getenv("ZAMMAD_GROUP")

local receive_url = "http://localhost:8080/v1/receive/%2B"..string.sub(pluginInputData.Params.number, 2)
local zammad_url = string.format("http://%s:%s", ZAMMAD_NGINX_HOST, ZAMMAD_NGINX_PORT)

-- create a new ticket on behalf of the customer
function createTicket(customer, message)
    -- define the ticket's attributes using a customer object and the message received
    data = {
       title = customer.mobile.." via Signal",
       state = "new",
       group = GROUP,
       customer_id = customer.id,
       article = {
           body = message,
       }
   }

   -- send the api call
   response, error_message = http.request("POST", zammad_url.."/api/v1/tickets", {
       headers={
           ["Authorization"]=string.format("Bearer %s", ZAMMAD_AUTH_TOKEN),
           ["Content-Type"]="application/json",
           ["X-On-Behalf-Of"]=customer.id,
       },
       body = json.encode(data)
   })

   return response, error_message
end

-- create a new article in an existing ticket
function receiveReply(ticket, message)
    -- define the article's attributes using a ticket object and the message received
   data = {
       ticket_id = ticket.id,
       body = message,
       type = "note",
       origin_by_id = ticket.customer_id
   }
 
   -- send the api call
   response, error_message = http.request("POST", zammad_url.."/api/v1/ticket_articles", {
       headers={
           ["Authorization"]=string.format("Bearer %s", ZAMMAD_AUTH_TOKEN),
           ["Content-Type"]="application/json",
           ["X-On-Behalf-Of"]=ticket.customer,
       },
       body = json.encode(data)
   })

   return response, error_message
end

-- create a new customer object
function createCustomer(customer_number)
    -- define the customer's attributes using the customer number
   data = {
       mobile = customer_number,
       role = {"Customer"}
   }

   -- send the api call
   response, error_message = http.request("POST", zammad_url.."/api/v1/users", {
       headers={
           ["Authorization"]=string.format("Bearer %s", ZAMMAD_AUTH_TOKEN),
           ["Content-Type"]="application/json",
       },
       body = json.encode(data)
   })

   return response, error_message
end

-- query for an existing ticket
function getTicket(customer_number)
    -- search for a ticket that is either (new or open) and has this customer number
   query = "%28state.name:new%20OR%20state.name:open%29%20AND%20customer.mobile:"..customer_number

   -- send the api call
   response, error_message = http.request("GET", zammad_url.."/api/v1/tickets/search?query="..query, {
       headers={
           ["Authorization"]=string.format("Bearer %s", ZAMMAD_AUTH_TOKEN),
           ["Content-Type"]="application/json",
       },
   })

   return response["body"]
end

-- query for an existing customer
function getCustomer(customer_number)
   -- search for a customer that has this customer number
   query = customer_number

   -- send the api call
   response, error_message = http.request("GET", zammad_url.."/api/v1/users/search?query="..query, {
       headers={
           ["Authorization"]=string.format("Bearer %s", ZAMMAD_AUTH_TOKEN),
           ["Content-Type"]="application/json",
       },
   })

   return response["body"]
end

-- add the received message to Zammad
function addMessageToZammad(customer_number, message)
    -- search if a ticket for the customer exists
   ticket = json.decode(getTicket(customer_number))[1]

   -- if the ticket DOESN'T exist
   if ticket == nil then
        -- search if the customer exists
        customer = json.decode(getCustomer(customer_number))[1]

        -- if the customer DOESN'T exist
        if customer == nil then
            -- create the customer
            customer = json.decode(createCustomer(customer_number))[1]
        end

        -- create a new ticket for the customer
        createTicket(customer, message)
   -- if the ticket exists   
   else
        -- add a reply to the ticket
        receiveReply(ticket, message)
   end
end

-- get new message from Signal and them to Zammad
function receiveSignalMessages()
    -- receive the new messages from Signal
    response, error_message = http.request("GET", receive_url, {
        timeout="30s",
        headers={
            ["Content-Type"]="application/json"
        },
    })

    -- get the JSON response
    local body = json.decode(response["body"])

    -- iterate through the response and get the messages
    for _, v in pairs(body) do
        m = v.envelope.dataMessage
        customer_number = v.envelope.source

        -- add the message to Zammad
        if m ~= nil then
            addMessageToZammad(customer_number, m.message)
        end
    end
end

receiveSignalMessages()

