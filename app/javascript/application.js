import { Application } from "@hotwired/stimulus"
import ChannelFormController from "controllers/channel_form_controller"

const application = Application.start()
application.register("channel-form", ChannelFormController)
