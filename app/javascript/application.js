import { Application } from "@hotwired/stimulus"
import ChannelFormController from "controllers/channel_form_controller"
import PublicationActionsController from "controllers/publication_actions_controller"
import PublicationCardController from "controllers/publication_card_controller"
import PublicationConfirmationController from "controllers/publication_confirmation_controller"
import ResendCodeController from "controllers/resend_code_controller"

const application = Application.start()
application.register("channel-form", ChannelFormController)
application.register("publication-actions", PublicationActionsController)
application.register("publication-card", PublicationCardController)
application.register("publication-confirmation", PublicationConfirmationController)
application.register("resend-code", ResendCodeController)
