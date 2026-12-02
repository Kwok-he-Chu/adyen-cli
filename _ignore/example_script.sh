git clone git@github.com:adyen-examples/adyen-step-by-step-integration-workshop.git


#export ADYEN_MANAGEMENT_API_KEY=<your-management-api-key>
#ADYEN_MERCHANT_ACCOUNT=<your_merchant_account>


go run ./src/adyen-cli setup-integration \
  --management-api-key "$ADYEN_MANAGEMENT_API_KEY" \
  --merchant-account  "$ADYEN_MERCHANT_ACCOUNT" \
  --webhook-url  https://adyen.com \
  --allowed-origin       https://*.github.dev/

  
# most .env to .application.properties

