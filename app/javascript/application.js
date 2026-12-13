import { Application } from "@hotwired/stimulus"
import ChannelFormController from "controllers/channel_form_controller"
import PublicationCardController from "controllers/publication_card_controller"

const application = Application.start()
application.register("channel-form", ChannelFormController)
application.register("publication-card", PublicationCardController)
