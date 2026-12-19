import { Application } from "@hotwired/stimulus"
import ChannelFormController from "controllers/channel_form_controller"
import PublicationActionsController from "controllers/publication_actions_controller"
import PublicationCardController from "controllers/publication_card_controller"
import PublicationConfirmationController from "controllers/publication_confirmation_controller"
import PublicationDeletionController from "controllers/publication_deletion_controller"
import PublicationLinkController from "controllers/publication_link_controller"
import ResendCodeController from "controllers/resend_code_controller"

const application = Application.start()
application.register("channel-form", ChannelFormController)
application.register("publication-actions", PublicationActionsController)
application.register("publication-card", PublicationCardController)
application.register("publication-confirmation", PublicationConfirmationController)
application.register("publication-deletion", PublicationDeletionController)
application.register("publication-link", PublicationLinkController)
application.register("resend-code", ResendCodeController)
